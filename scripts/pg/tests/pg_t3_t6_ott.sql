-- T3 (uso unico/replay), T4 (expiracao), T5 (substituicao), T6 (confusao de tipo/usuario), T12/T13 (parte SQL):
-- funcoes de app_auth chamadas COMO app_api (o papel real do backend). Revertido (ROLLBACK).
begin;
create function pg_temp.mk(p_email text, p_needs boolean default false) returns uuid language plpgsql as $f$
declare v uuid;
begin
  set local role app_api;
  v := app_auth.create_user(p_email, '$argon2id$v=19$m=19456,t=2,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g',
                            '{"full_name":"Zz"}'::jsonb, p_needs);
  reset role; return v;
end $f$;
create function pg_temp.h(t text) returns bytea language sql as $$ select sha256(convert_to(t, 'UTF8')) $$;

do $t$
declare
  failures text[] := '{}';
  a uuid := pg_temp.mk('zz.t3.a@habitafrance.test', true);
  b uuid := pg_temp.mk('zz.t3.b@habitafrance.test');
  r record; n int; sid uuid; ok boolean;
begin
  update app_auth.users set email_confirmed_at = null where id = a;   -- convidado ainda nao confirmado
  set local role app_api;
  -- ---------- T3: uso unico ----------
  perform app_auth.ott_issue(a, 'invite', pg_temp.h('inv-1'), 3600, b, 'https://app.test/');
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('inv-1'), 'invite');
  if n <> 1 then failures := failures || format('T3a 1o redeem devolveu %s linhas', n); end if;
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('inv-1'), 'invite');
  if n <> 0 then failures := failures || text 'T3b REPLAY aceito (2o redeem)'; end if;
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('inv-1'), null);
  if n <> 0 then failures := failures || text 'T3c replay sem kind aceito'; end if;
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('nao-existe'), null);
  if n <> 0 then failures := failures || text 'T3d token inexistente aceito'; end if;

  reset role;
  if (select email_confirmed_at from app_auth.users where id = a) is null then failures := failures || text 'T3e resgate de invite nao confirmou o e-mail'; end if;
  set local role app_api;

  -- ---------- T6: confusao de tipo ----------
  perform app_auth.ott_issue(a, 'invite', pg_temp.h('inv-2'), 3600, null, null);
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('inv-2'), 'recovery');
  if n <> 0 then failures := failures || text 'T6a token invite serviu como recovery'; end if;
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('inv-2'), 'confirmation');
  if n <> 0 then failures := failures || text 'T6b token invite serviu como confirmation'; end if;
  -- uma tentativa com kind errado NAO queima o token
  select o_user_id into r from app_auth.ott_redeem(pg_temp.h('inv-2'), 'invite');
  if r.o_user_id is distinct from a then failures := failures || text 'T6c token invite legitimo nao resgatado depois de tentativa errada'; end if;
  -- token de A devolve A (nunca B): quem decide a conta e o token, nao o chamador
  perform app_auth.ott_issue(a, 'recovery', pg_temp.h('rec-a'), 3600, null, null);
  select o_user_id into r from app_auth.ott_redeem(pg_temp.h('rec-a'), 'recovery');
  if r.o_user_id is distinct from a or r.o_user_id = b then failures := failures || text 'T6d token de A resolveu para outra conta'; end if;
  -- um hash nao pode ser reutilizado por outro usuario/tipo (UNIQUE) e hash curto e recusado
  begin perform app_auth.ott_issue(b, 'recovery', pg_temp.h('rec-a'), 3600, null, null); failures := failures || text 'T6e mesmo hash aceito para outro usuario';
  exception when unique_violation then null; end;
  begin perform app_auth.ott_issue(b, 'recovery', '\x00ff'::bytea, 3600, null, null); failures := failures || text 'T6f hash de tamanho errado aceito';
  exception when check_violation then null; end;
  begin perform app_auth.ott_issue(b, 'admin', pg_temp.h('x'), 3600, null, null); failures := failures || text 'T6g kind inventado aceito';
  exception when check_violation then null; end;

  -- ---------- T5: substituicao (« Renvoyer » invalida o link anterior) ----------
  perform app_auth.ott_issue(b, 'recovery', pg_temp.h('rb-1'), 3600, null, null);
  perform app_auth.ott_issue(b, 'recovery', pg_temp.h('rb-2'), 3600, null, null);
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('rb-1'), 'recovery');
  if n <> 0 then failures := failures || text 'T5a link antigo continua valido apos reenvio'; end if;
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('rb-2'), 'recovery');
  if n <> 1 then failures := failures || text 'T5b link novo nao funciona'; end if;
  reset role;
  if (select count(*) from app_auth.one_time_tokens where user_id = b and kind = 'recovery' and consumed_at is null and superseded_at is null) <> 0 then
    failures := failures || text 'T5c sobrou token ativo'; end if;
  set local role app_api;
  perform app_auth.ott_issue(b, 'recovery', pg_temp.h('rb-3'), 3600, null, null);
  perform app_auth.ott_issue(b, 'recovery', pg_temp.h('rb-4'), 3600, null, null);
  perform app_auth.ott_issue(b, 'invite',   pg_temp.h('rb-5'), 3600, null, null);   -- outro tipo: independente
  reset role;
  if (select count(*) from app_auth.one_time_tokens where user_id = b and consumed_at is null and superseded_at is null) <> 2 then
    failures := failures || text 'T5d esperado 1 ativo por (usuario,tipo) = 2 ativos'; end if;
  begin
    insert into app_auth.one_time_tokens (user_id, kind, token_hash, expires_at) values (b, 'recovery', pg_temp.h('burla'), now() + interval '1 h');
    failures := failures || text 'T5e indice parcial nao impede 2 ativos';
  exception when unique_violation then null; end;

  -- ---------- T4: expiracao ----------
  set local role app_api;
  perform app_auth.ott_issue(a, 'recovery', pg_temp.h('exp-1'), 3600, null, null);
  reset role;
  update app_auth.one_time_tokens set expires_at = now() - interval '1 second' where token_hash = pg_temp.h('exp-1');
  set local role app_api;
  select count(*) into n from app_auth.ott_redeem(pg_temp.h('exp-1'), 'recovery');
  if n <> 0 then failures := failures || text 'T4a token expirado aceito'; end if;
  -- sessao com not_after vencido e recusada pelo hook e por session_valid
  sid := app_auth.session_create(a, 'password', 3600, pg_temp.h('rt-a'), 'ua', null);
  if not app_auth.session_valid(sid, a) then failures := failures || text 'T4b sessao nova invalida'; end if;
  reset role;
  update app_auth.sessions set not_after = now() - interval '1 second' where id = sid;
  set local role app_api;
  if app_auth.session_valid(sid, a) then failures := failures || text 'T4c sessao vencida valida'; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'session_id', sid)::text, true);
  set local role authenticated;
  begin perform app_auth_hooks.pre_request(); failures := failures || text 'T4d pre_request aceitou sessao vencida';
  exception when sqlstate 'PT401' then null; end;
  reset role;

  -- ---------- T12/T13 (parte SQL): password_set ----------
  set local role app_api;
  perform app_auth.ott_issue(a, 'invite', pg_temp.h('inv-3'), 3600, null, null);
  perform app_auth.ott_redeem(pg_temp.h('inv-3'), 'invite');
  perform app_auth.ott_issue(a, 'recovery', pg_temp.h('rec-pend'), 3600, null, null);   -- link pendente
  sid := app_auth.session_create(a, 'invite', 900, pg_temp.h('rt-inv'), null, null);
  declare other uuid := app_auth.session_create(a, 'password', 900, pg_temp.h('rt-other'), null, null);
  begin
    -- sem p_clear_needs: needs_completion INALTERADO
    perform app_auth.password_set(a, '$2a$10$abcdefghijklmnopqrstuuABCDEFGHIJKLMNOPQRSTUVWXYZ01234', sid, false);
    select o_needs_completion into ok from app_auth.user_lookup(a);
    if ok is not true then failures := failures || text 'T13a needs_completion zerado sem p_clear_needs'; end if;
    if app_auth.session_valid(other, a) then failures := failures || text 'T12a outras sessoes nao foram revogadas'; end if;
    if not app_auth.session_valid(sid, a) then failures := failures || text 'T12b sessao atual foi revogada'; end if;
    select count(*) into n from app_auth.ott_redeem(pg_temp.h('rec-pend'), 'recovery');
    if n <> 0 then failures := failures || text 'T12c link de recovery pendente sobreviveu a troca de senha'; end if;
    perform app_auth.password_set(a, '$2a$10$abcdefghijklmnopqrstuuABCDEFGHIJKLMNOPQRSTUVWXYZ01234', sid, true);
    select o_needs_completion into ok from app_auth.user_lookup(a);
    if ok is not false then failures := failures || text 'T13b needs_completion nao zerou com p_clear_needs'; end if;
    if (select o_origin from app_auth.session_info(sid)) <> 'password' then failures := failures || text 'T13c sessao de OTT manteve origem apos trocar senha'; end if;
    -- hash em claro e recusado
    begin perform app_auth.password_set(a, 'senha-em-claro', sid, false); failures := failures || text 'T12d senha em claro aceita como hash';
    exception when sqlstate '22023' then null; end;
  end;
  reset role;

  if array_length(failures, 1) is not null then
    raise exception E'pg_t3_t6 : % FAIL\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'pg_t3_t6 : OK (T3a-d, T4a-d, T5a-e, T6a-g, T12a-d, T13a-c)';
end $t$;
rollback;
