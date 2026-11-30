package fr.habitafrance.fichier.repository;

import java.util.UUID;

/**
 * Predicados de acesso a arquivos avaliados no banco COM OS DIREITOS DO CHAMADOR (papel {@code
 * authenticated} + claims, somente leitura): é a RLS/os predicados SQL existentes que decidem.
 */
public interface FileAccessRepository {
  /** {@code public.can_access_edl(edlId)} como o chamador. */
  boolean canAccessEdl(UUID user, long edlId);

  /**
   * O arquivo do cofre é de um documento ATIVO que o chamador pode ler (bailleur ligado por
   * contrato assinado — F1 — ou por candidatura com consentimento — F2): espelho da política {@code
   * documents_coffre_proprietaire_select} OU {@code documents_coffre_candidature_select}.
   */
  boolean coffreDocumentReadable(UUID user, String storagePath);
}
