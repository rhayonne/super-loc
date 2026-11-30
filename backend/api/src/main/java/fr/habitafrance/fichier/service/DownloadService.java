package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileDownload;
import fr.habitafrance.fichier.model.SignedRead;

/**
 * Leitura de arquivos privados: em fluxo (RLS revalidada a cada leitura) ou por URL pré-assinada
 * curta.
 */
public interface DownloadService {
  FileDownload open(UserId caller, BucketName bucket, String path);

  SignedRead sign(UserId caller, BucketName bucket, String path, int expiresInSeconds);
}
