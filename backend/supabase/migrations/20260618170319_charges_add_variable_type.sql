
ALTER TABLE "Immeuble_Charges" DROP CONSTRAINT "Immeuble_Charges_type_check";
ALTER TABLE "Immeuble_Charges" ADD CONSTRAINT "Immeuble_Charges_type_check"
  CHECK (type IN ('inclus', 'fixe', 'variable'));

ALTER TABLE "Chambre_Charges" DROP CONSTRAINT "Chambre_Charges_type_check";
ALTER TABLE "Chambre_Charges" ADD CONSTRAINT "Chambre_Charges_type_check"
  CHECK (type IN ('inclus', 'fixe', 'variable'));
