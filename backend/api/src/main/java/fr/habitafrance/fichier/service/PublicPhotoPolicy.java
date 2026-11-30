package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.StorageArea;
import fr.habitafrance.fichier.model.StorageObject;

/** photos_auth_insert / photos_owner_delete: só na própria pasta; a leitura é pública. */
final class PublicPhotoPolicy implements AreaPolicy {
  @Override
  public StorageArea area() {
    return StorageArea.PUBLIC_PHOTO;
  }

  @Override
  public boolean canWrite(UserId caller, StorageObject object) {
    return object.isOwnedBy(caller.value());
  }

  @Override
  public boolean canRead(UserId caller, StorageObject object) {
    return true;
  }

  @Override
  public boolean canDelete(UserId caller, StorageObject object) {
    return object.isOwnedBy(caller.value());
  }
}
