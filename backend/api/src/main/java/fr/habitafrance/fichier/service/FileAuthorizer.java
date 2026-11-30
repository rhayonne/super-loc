package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.StorageObject;

/**
 * « Quem pode o quê » em cada arquivo: equivalente em Java das 11 políticas de {@code
 * storage.objects}. Toda recusa é um 403 com a MESMA mensagem (sem oráculo de existência).
 */
public interface FileAuthorizer {
  void requireWrite(UserId caller, StorageObject object);

  void requireRead(UserId caller, StorageObject object);

  void requireDelete(UserId caller, StorageObject object);
}
