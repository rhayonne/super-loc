
-- Add date_of_birth column
ALTER TABLE "Users_Client" ADD COLUMN IF NOT EXISTS date_of_birth date;

-- Update trigger to save date_of_birth from auth metadata
CREATE OR REPLACE FUNCTION handle_new_auth_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER AS $$
declare
  v_type_code text;
  v_type_id   bigint;
  v_active    boolean;
begin
  v_type_code := coalesce(new.raw_user_meta_data ->> 'type_code', 'locataire');

  select id into v_type_id
  from public."User_Types_Reference"
  where code = v_type_code;

  if v_type_id is null then
    select id into v_type_id
    from public."User_Types_Reference"
    where code = 'locataire';
    v_type_code := 'locataire';
  end if;

  -- Proprietaire aguarda ativação; os demais são ativos imediatamente.
  v_active := (v_type_code <> 'proprietaire');

  insert into public."Users_Client" (id, email, full_name, phone, age, date_of_birth, type_user_id, active)
  values (
    new.id,
    new.email,
    new.raw_user_meta_data ->> 'full_name',
    new.raw_user_meta_data ->> 'phone',
    (new.raw_user_meta_data ->> 'age')::int,
    (new.raw_user_meta_data ->> 'date_of_birth')::date,
    v_type_id,
    v_active
  )
  on conflict (id) do update set
    email         = excluded.email,
    full_name     = coalesce(excluded.full_name, public."Users_Client".full_name),
    phone         = coalesce(excluded.phone, public."Users_Client".phone),
    age           = coalesce(excluded.age, public."Users_Client".age),
    date_of_birth = coalesce(excluded.date_of_birth, public."Users_Client".date_of_birth);

  return new;
end;
$$;
