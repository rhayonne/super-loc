package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.StorageArea;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.repository.FileAccessRepository;

/**
 * documents_coffre_owner (tudo, só o dono) + documents_coffre_proprietaire_select /
 * _candidature_select (leitura por quem o banco diz que pode, só de documento ATIVO). Nunca
 * escrita/remoção de terceiros.
 */
final class CoffrePolicy implements AreaPolicy {
  private final FileAccessRepository access;

  CoffrePolicy(FileAccessRepository access) {
    this.access = access;
  }

  @Override
  public StorageArea area() {
    return StorageArea.COFFRE;
  }

  @Override
  public boolean canWrite(UserId caller, StorageObject object) {
    return object.isOwnedBy(caller.value());
  }

  @Override
  public boolean canRead(UserId caller, StorageObject object) {
    return object.isOwnedBy(caller.value())
        || access.coffreDocumentReadable(caller.value(), object.path().value());
  }

  @Override
  public boolean canDelete(UserId caller, StorageObject object) {
    return object.isOwnedBy(caller.value());
  }
}
