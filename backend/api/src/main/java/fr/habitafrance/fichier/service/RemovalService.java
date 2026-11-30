package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.BucketName;
import java.util.List;

/** Remoção de arquivos (tudo ou nada: um caminho negado impede os demais). */
public interface RemovalService {
  List<String> remove(UserId caller, BucketName bucket, List<String> paths);
}
