package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.StorageArea;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.repository.FileAccessRepository;

/**
 * documents_edl_insert/select: as duas partes ({@code can_access_edl}). documents_edl_delete:
 * acesso E ter sido quem enviou (o dono está na pasta do caminho, gerada pelo servidor).
 */
final class EdlFilePolicy implements AreaPolicy {
  private final FileAccessRepository access;

  EdlFilePolicy(FileAccessRepository access) {
    this.access = access;
  }

  @Override
  public StorageArea area() {
    return StorageArea.EDL_FILE;
  }

  @Override
  public boolean canWrite(UserId caller, StorageObject object) {
    return access.canAccessEdl(caller.value(), object.edlId());
  }

  @Override
  public boolean canRead(UserId caller, StorageObject object) {
    return access.canAccessEdl(caller.value(), object.edlId());
  }

  @Override
  public boolean canDelete(UserId caller, StorageObject object) {
    return access.canAccessEdl(caller.value(), object.edlId()) && object.isOwnedBy(caller.value());
  }
}
