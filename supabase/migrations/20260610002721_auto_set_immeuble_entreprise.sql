
-- Ao criar um imóvel, herda a empresa do criador (owner) automaticamente.
-- Garante o scoping multi-tenant sem depender do cliente.
CREATE OR REPLACE FUNCTION public.set_immeuble_entreprise()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NEW.entreprise_id IS NULL AND NEW.owner_id IS NOT NULL THEN
    SELECT entreprise_id INTO NEW.entreprise_id
    FROM public."Users_Client" WHERE id = NEW.owner_id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_set_immeuble_entreprise ON public."Immeubles";
CREATE TRIGGER trg_set_immeuble_entreprise
  BEFORE INSERT ON public."Immeubles"
  FOR EACH ROW EXECUTE FUNCTION public.set_immeuble_entreprise();
