
-- 1. Adicionar phone e age à tabela Users_Client
ALTER TABLE "Users_Client"
  ADD COLUMN IF NOT EXISTS phone text,
  ADD COLUMN IF NOT EXISTS age int;

-- 2. Atualizar o trigger para salvar phone e age dos metadados de auth
CREATE OR REPLACE FUNCTION handle_new_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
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

  insert into public."Users_Client" (id, email, full_name, phone, age, type_user_id, active)
  values (
    new.id,
    new.email,
    new.raw_user_meta_data ->> 'full_name',
    new.raw_user_meta_data ->> 'phone',
    (new.raw_user_meta_data ->> 'age')::int,
    v_type_id,
    v_active
  )
  on conflict (id) do update set
    email     = excluded.email,
    full_name = coalesce(excluded.full_name, public."Users_Client".full_name),
    phone     = coalesce(excluded.phone, public."Users_Client".phone),
    age       = coalesce(excluded.age, public."Users_Client".age);

  return new;
end;
$$;

-- 3. Criar tabela Demandes_Contact
CREATE TABLE IF NOT EXISTS "Demandes_Contact" (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  created_at      timestamptz DEFAULT now() NOT NULL,
  locataire_id    uuid NOT NULL REFERENCES "Users_Client"(id) ON DELETE CASCADE,
  chambre_id      bigint REFERENCES "Chambres"(id) ON DELETE SET NULL,
  immeuble_id     bigint REFERENCES "Immeubles"(id) ON DELETE SET NULL,
  contact_etabli  boolean DEFAULT false NOT NULL
);

-- 4. Habilitar RLS
ALTER TABLE "Demandes_Contact" ENABLE ROW LEVEL SECURITY;

-- Locataire pode criar e ver as suas próprias demandas
CREATE POLICY "locataire_insert_demande" ON "Demandes_Contact"
  FOR INSERT TO authenticated
  WITH CHECK (locataire_id = auth.uid());

CREATE POLICY "locataire_select_demande" ON "Demandes_Contact"
  FOR SELECT TO authenticated
  USING (locataire_id = auth.uid());

-- Proprietaire pode ver demandas dos seus imóveis
CREATE POLICY "proprietaire_select_demande" ON "Demandes_Contact"
  FOR SELECT TO authenticated
  USING (
    immeuble_id IN (
      SELECT id FROM "Immeubles" WHERE owner_id = auth.uid()
    )
  );

-- Proprietaire pode atualizar contact_etabli
CREATE POLICY "proprietaire_update_demande" ON "Demandes_Contact"
  FOR UPDATE TO authenticated
  USING (
    immeuble_id IN (
      SELECT id FROM "Immeubles" WHERE owner_id = auth.uid()
    )
  )
  WITH CHECK (
    immeuble_id IN (
      SELECT id FROM "Immeubles" WHERE owner_id = auth.uid()
    )
  );
