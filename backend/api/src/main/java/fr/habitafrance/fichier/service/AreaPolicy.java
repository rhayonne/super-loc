package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.StorageArea;
import fr.habitafrance.fichier.model.StorageObject;

/**
 * Regras de uma área de armazenamento (uma implementação por prefixo; polimorfismo, sem {@code
 * switch}).
 */
interface AreaPolicy {
  StorageArea area();

  boolean canWrite(UserId caller, StorageObject object);

  boolean canRead(UserId caller, StorageObject object);

  boolean canDelete(UserId caller, StorageObject object);
}
