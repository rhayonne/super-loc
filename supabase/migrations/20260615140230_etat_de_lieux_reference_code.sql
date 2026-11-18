alter table public.etat_de_lieux add column if not exists code text;

create or replace function public.edl_slug(p text, n int default 4)
returns text language sql immutable as $$
  select upper(substr(regexp_replace(coalesce(p, ''), '[^A-Za-z]', '', 'g'), 1, n));
$$;

create or replace function public.edl_initials(p text)
returns text language sql immutable as $$
  select upper(substr(string_agg(left(w, 1), '' order by ord), 1, 2))
  from (
    select w, ord
    from regexp_split_to_table(trim(coalesce(p, '')), '\s+')
         with ordinality as t(w, ord)
    where w <> ''
  ) s;
$$;

create or replace function public.build_edl_code(
  p_immeuble_id bigint,
  p_locataire_id uuid,
  p_type_edl text,
  p_date date
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imm  text;
  v_loc  text;
  v_base text;
  v_rand text;
  v_code text;
  v_alpha text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  i int;
begin
  select coalesce(nullif(edl_slug(im.city, 4), ''),
                  nullif(edl_slug(im.name, 4), ''), 'IMM')
    into v_imm
  from "Immeubles" im where im.id = p_immeuble_id;
  if v_imm is null then v_imm := 'IMM'; end if;

  if p_locataire_id is not null then
    select edl_initials(u.full_name) into v_loc
    from "Users_Client" u where u.id = p_locataire_id;
  end if;
  if v_loc is null or v_loc = '' then v_loc := 'LOC'; end if;

  v_base := 'EDL-'
         || (case when p_type_edl = 'sortie' then 'S' else 'E' end)
         || '-' || v_imm || '-' || v_loc
         || '-' || to_char(p_date, 'YYMMDD') || '-';

  loop
    v_rand := '';
    for i in 1..4 loop
      v_rand := v_rand || substr(v_alpha, 1 + floor(random() * length(v_alpha))::int, 1);
    end loop;
    v_code := v_base || v_rand;
    exit when not exists (select 1 from "etat_de_lieux" where code = v_code);
  end loop;

  return v_code;
end;
$$;

create or replace function public.set_edl_code()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.code is null or new.code = '' then
    new.code := build_edl_code(new.immeuble_id, new.locataire_id, new.type_edl, new.date_etat_lieux);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_set_edl_code on public.etat_de_lieux;
create trigger trg_set_edl_code
  before insert on public.etat_de_lieux
  for each row execute function public.set_edl_code();

do $$
declare r record;
begin
  for r in select id, immeuble_id, locataire_id, type_edl, date_etat_lieux
           from "etat_de_lieux" where code is null or code = '' loop
    update "etat_de_lieux"
       set code = build_edl_code(r.immeuble_id, r.locataire_id, r.type_edl, r.date_etat_lieux)
     where id = r.id;
  end loop;
end $$;

create unique index if not exists etat_de_lieux_code_unique
  on public.etat_de_lieux (code);
