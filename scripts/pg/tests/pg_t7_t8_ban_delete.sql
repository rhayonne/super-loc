-- T7 (banido) e T8 (apagado): recusados em login/sessao/refresh/OTT e, sobretudo, o ACCESS TOKEN ja emitido e recusado
-- NA HORA pelo hook pre_request (errcode PT401 -> HTTP 401 no PostgREST). T15f: resposta uniforme do hook.
begin;
create function pg_temp.mk(p_email text, p_type text default 'locataire') returns uuid language plpgsql as $f$
declare v uuid;
begin
  set local role app_api;
  v := app_auth.create_user(p_email, '$argon2id$v=19$m=19456,t=2,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g',
                            jsonb_build_object('full_name', 'Zz', 'type_code', p_type));
  reset role; return v;
end $f$;
create function pg_temp.h(t text) returns bytea language sql as $$ select sha256(convert_to(t, 'UTF8')) $$;
-- chama o hook como o PostgREST: papel authenticated + claims; devolve 'ok' ou 'sqlstate|mensagem'
create function pg_temp.hook(p_sub text, p_sid text) returns text language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'role', 'authenticated', 'session_id', p_sid)::text, true);
  set local role authenticated;
  begin perform app_auth_hooks.pre_request(); reset role; return 'ok';
  exception when others then reset role; return sqlstate || '|' || sqlerrm; end;
end $f$;

do $t$
declare
  failures text[] := '{}';
  u uuid := pg_temp.mk('zz.t7.u@habitafrance.test');
  w uuid := pg_temp.mk('zz.t7.w@habitafrance.test');      -- usuario vizinho: nao pode ser afetado
  d uuid := pg_temp.mk('zz.t8.d@habitafrance.test');
  okb boolean; s1 uuid; s2 uuid; sw uuid; sd uuid; sd2 uuid; n int; st text; msgs text[] := '{}'; m text; r record;
begin
  set local role app_api;
  s1 := app_auth.session_create(u, 'password', 900, pg_temp.h('u1'), 'ua', null);
  s2 := app_auth.session_create(u, 'password', 900, pg_temp.h('u2'), 'ua', null);
  sw := app_auth.session_create(w, 'password', 900, pg_temp.h('w1'), 'ua', null);
  reset role;
  if pg_temp.hook(u::text, s1::text) <> 'ok' then failures := failures || text 'T7-sanidade sessao valida recusada'; end if;

  -- ---------- T7: banir ----------
  set local role app_api;
  perform app_auth.user_ban(u, now() + interval '1 day');
  reset role;
  st := pg_temp.hook(u::text, s1::text);
  if st not like 'PT401|%' then failures := failures || format('T7a access token de banido aceito/outro erro (%s)', st); end if;
  if pg_temp.hook(u::text, s2::text) not like 'PT401|%' then failures := failures || text 'T7b 2a sessao do banido aceita'; end if;
  if pg_temp.hook(w::text, sw::text) <> 'ok' then failures := failures || text 'T7c ban afetou outro usuario'; end if;
  set local role app_api;
  select (o_banned_until is not null and o_banned_until > now()) into okb from app_auth.login_lookup('zz.t7.u@habitafrance.test') limit 1;
  if okb is not true then failures := failures || text 'T7d login_lookup nao expoe banned_until (backend nao consegue recusar)'; end if;
  begin perform app_auth.session_create(u, 'password', 900, pg_temp.h('u3'), null, null); failures := failures || text 'T7e sessao nova criada para banido';
  exception when sqlstate '42501' then null; end;
  select o_status into st from app_auth.refresh_rotate(pg_temp.h('u1'), pg_temp.h('u1n'), 10);
  if st <> 'invalid' then failures := failures || format('T7f refresh de banido: %s', st); end if;
  perform app_auth.ott_issue(u, 'recovery', pg_temp.h('ban-rec'), 3600, null, null);
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('ban-rec'), 'recovery');
  if n <> 0 then failures := failures || text 'T7g OTT de banido resgatado'; end if;
  -- banimento com data PASSADA = nao banido; desbanir (null) libera NOVAS sessoes, mas as antigas continuam mortas
  perform app_auth.user_ban(u, null);
  reset role;
  if pg_temp.hook(u::text, s1::text) not like 'PT401|%' then failures := failures || text 'T7h sessao revogada pelo ban ressuscitou ao desbanir'; end if;
  set local role app_api;
  s1 := app_auth.session_create(u, 'password', 900, pg_temp.h('u4'), null, null);
  reset role;
  if pg_temp.hook(u::text, s1::text) <> 'ok' then failures := failures || text 'T7i sessao nova apos desbanir recusada'; end if;

  -- logout (scope local) = efeito imediato; as outras sessoes do usuario seguem; global derruba todas
  set local role app_api;
  s2 := app_auth.session_create(u, 'password', 900, pg_temp.h('u5'), null, null);
  perform app_auth.revoke_sessions(u, s2, 'local', 'logout');
  reset role;
  if pg_temp.hook(u::text, s2::text) not like 'PT401|%' then failures := failures || text 'T7j logout local nao revogou'; end if;
  if pg_temp.hook(u::text, s1::text) <> 'ok' then failures := failures || text 'T7k logout local derrubou outra sessao'; end if;
  set local role app_api; perform app_auth.revoke_sessions(u, null, 'global', 'logout'); reset role;
  if pg_temp.hook(u::text, s1::text) not like 'PT401|%' then failures := failures || text 'T7l logout global nao revogou'; end if;

  -- ---------- T8: apagar ----------
  set local role app_api;
  sd := app_auth.session_create(d, 'password', 900, pg_temp.h('d1'), null, null);
  sd2 := app_auth.session_create(d, 'password', 900, pg_temp.h('d2'), null, null);
  reset role;
  if not exists (select 1 from public."Users_Client" where id = d) then failures := failures || text 'T8-sanidade Users_Client nao foi criado pelo trigger'; end if;
  set local role app_api;
  if app_auth.user_delete(d) is not true then failures := failures || text 'T8a user_delete nao apagou'; end if;
  select count(*) into n from app_auth.login_lookup('zz.t8.d@habitafrance.test');
  if n <> 0 then failures := failures || text 'T8b login_lookup ainda acha o usuario apagado'; end if;
  select o_status into st from app_auth.refresh_rotate(pg_temp.h('d1'), pg_temp.h('d1n'), 10);
  if st <> 'invalid' then failures := failures || format('T8c refresh de apagado: %s', st); end if;
  reset role;
  if pg_temp.hook(d::text, sd::text) not like 'PT401|%' then failures := failures || text 'T8d access token de apagado aceito'; end if;
  if exists (select 1 from public."Users_Client" where id = d) then failures := failures || text 'T8e cascata: Users_Client permaneceu'; end if;
  if exists (select 1 from app_auth.sessions where user_id = d) or exists (select 1 from app_auth.refresh_tokens rt where not exists (select 1 from app_auth.sessions s where s.id = rt.session_id)) then
    failures := failures || text 'T8f sessoes/refresh tokens orfaos'; end if;
  if pg_temp.hook(w::text, sw::text) <> 'ok' then failures := failures || text 'T8g apagar afetou outro usuario'; end if;

  -- ---------- T15f: o hook nao distingue as causas (mesmo sqlstate e MESMA mensagem) ----------
  set local role app_api;
  perform app_auth.revoke_sessions(w, sw, 'local', 'logout');
  reset role;
  msgs := array[
    pg_temp.hook(w::text, sw::text),                                  -- revogada
    pg_temp.hook(w::text, gen_random_uuid()::text),                   -- inexistente
    pg_temp.hook(u::text, s1::text),                                  -- revogada de outro usuario
    pg_temp.hook(d::text, sd::text),                                  -- usuario apagado
    pg_temp.hook(w::text, null),                                      -- sem session_id
    pg_temp.hook(w::text, 'nao-e-uuid'),                              -- lixo
    pg_temp.hook('lixo', sw::text),                                   -- sub invalido
    pg_temp.hook(u::text, sw::text)                                   -- sessao de OUTRO usuario com sub trocado
  ];
  foreach m in array msgs loop
    if m <> msgs[1] or m not like 'PT401|%' then failures := failures || format('T15f resposta do hook difere: %s', m); end if;
  end loop;
  -- claims sem papel / anon / service_role passam sem consultar sessao (JWT interno) ; sem claims tambem
  perform set_config('request.jwt.claims', '', true);
  perform app_auth_hooks.pre_request();
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  set local role service_role; perform app_auth_hooks.pre_request(); reset role;

  if array_length(failures, 1) is not null then
    raise exception E'pg_t7_t8 : % FAIL\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'pg_t7_t8 : OK (T7a-l, T8a-g, T15f)';
end $t$;
rollback;
