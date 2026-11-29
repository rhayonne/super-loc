-- T10 (parte SQL, contrato para o backend): rotacao do refresh token, janela de reuso e revogacao da familia.
begin;
create function pg_temp.h(t text) returns bytea language sql as $$ select sha256(convert_to(t, 'UTF8')) $$;
do $t$
declare
  failures text[] := '{}';
  u uuid; sid uuid; r record; n int;
begin
  set local role app_api;
  u := app_auth.create_user('zz.t10@habitafrance.test', '$argon2id$v=19$m=19456,t=2,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g', '{}');
  sid := app_auth.session_create(u, 'password', 3600, pg_temp.h('r0'), 'ua', null);
  -- uso normal: r0 -> r1
  select * into r from app_auth.refresh_rotate(pg_temp.h('r0'), pg_temp.h('r1'), 10);
  if r.o_status <> 'ok' or r.o_session_id <> sid or r.o_user_id <> u then failures := failures || format('T10a rotacao normal: %s', r.o_status); end if;
  -- reuso DENTRO da janela (10 s): aceito (ex.: duas abas / resposta perdida), gera outro filho
  select * into r from app_auth.refresh_rotate(pg_temp.h('r0'), pg_temp.h('r1b'), 10);
  if r.o_status <> 'ok' then failures := failures || format('T10b reuso na janela recusado (%s)', r.o_status); end if;
  select * into r from app_auth.refresh_rotate(pg_temp.h('r1'), pg_temp.h('r2'), 10);
  if r.o_status <> 'ok' then failures := failures || format('T10c continuacao da cadeia recusada (%s)', r.o_status); end if;
  reset role;
  -- envelhece o uso de r0 (sem dormir): 60 s atras
  update app_auth.refresh_tokens set used_at = now() - interval '60 seconds' where token_hash = pg_temp.h('r0');
  set local role app_api;
  -- reuso FORA da janela: revoga a familia inteira
  select * into r from app_auth.refresh_rotate(pg_temp.h('r0'), pg_temp.h('r3'), 10);
  if r.o_status <> 'reuse' then failures := failures || format('T10d reuso fora da janela: %s (esperado reuse)', r.o_status); end if;
  if app_auth.session_valid(sid, u) then failures := failures || text 'T10e sessao continua valida apos reuso'; end if;
  select * into r from app_auth.refresh_rotate(pg_temp.h('r2'), pg_temp.h('r4'), 10);
  if r.o_status <> 'invalid' then failures := failures || format('T10f token legitimo da familia ainda aceito (%s)', r.o_status); end if;
  select * into r from app_auth.refresh_rotate(pg_temp.h('r3'), pg_temp.h('r5'), 10);
  if r.o_status <> 'invalid' then failures := failures || text 'T10g token gerado depois do reuso aceito'; end if;
  reset role;
  if (select count(*) from app_auth.refresh_tokens where session_id = sid and revoked_at is null) <> 0 then failures := failures || text 'T10h sobraram refresh tokens ativos'; end if;
  if not exists (select 1 from app_auth.audit_log where event = 'refresh_reuse' and user_id = u) then failures := failures || text 'T10i reuso nao auditado'; end if;
  if exists (select 1 from app_auth.audit_log where details::text ~* 'r0|token|hash') then failures := failures || text 'T10j auditoria com material de token'; end if;
  -- token desconhecido / de tamanho errado
  set local role app_api;
  select * into r from app_auth.refresh_rotate(pg_temp.h('nunca-existiu'), pg_temp.h('x'), 10);
  if r.o_status <> 'invalid' then failures := failures || text 'T10k token desconhecido aceito'; end if;
  -- sessao vencida
  sid := app_auth.session_create(u, 'password', 3600, pg_temp.h('s0'), null, null);
  reset role;
  update app_auth.sessions set not_after = now() - interval '1 second' where id = sid;
  set local role app_api;
  select * into r from app_auth.refresh_rotate(pg_temp.h('s0'), pg_temp.h('s1'), 10);
  if r.o_status <> 'invalid' then failures := failures || text 'T10l refresh de sessao vencida aceito'; end if;
  reset role;
  if array_length(failures, 1) is not null then
    raise exception E'pg_t10 : % FAIL\n - %', array_length(failures, 1), array_to_string(failures, E'\n - ');
  end if;
  raise notice 'pg_t10 : OK (T10a-l)';
end $t$;
rollback;
