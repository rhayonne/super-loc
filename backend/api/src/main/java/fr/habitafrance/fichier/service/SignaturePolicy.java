package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.StorageArea;
import fr.habitafrance.fichier.model.StorageObject;

/** documents_sig_all: a assinatura é só do dono, em tudo. */
final class SignaturePolicy implements AreaPolicy {
  @Override
  public StorageArea area() {
    return StorageArea.SIGNATURE;
  }

  @Override
  public boolean canWrite(UserId caller, StorageObject object) {
    return object.isOwnedBy(caller.value());
  }

  @Override
  public boolean canRead(UserId caller, StorageObject object) {
    return object.isOwnedBy(caller.value());
  }

  @Override
  public boolean canDelete(UserId caller, StorageObject object) {
    return object.isOwnedBy(caller.value());
  }
}
