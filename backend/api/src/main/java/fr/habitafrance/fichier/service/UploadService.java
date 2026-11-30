package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.UploadRequest;
import fr.habitafrance.fichier.model.UploadResult;
import fr.habitafrance.fichier.model.UploadSlot;

/**
 * Envio de arquivos em duas etapas: « quero enviar » (URL assinada) e « confirmo » (valida e
 * publica).
 */
public interface UploadService {
  UploadSlot requestUpload(UserId caller, UploadRequest request);

  UploadResult commit(UserId caller, String ticket);
}
