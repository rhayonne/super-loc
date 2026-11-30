package fr.habitafrance.fichier.model;

/**
 * Arquivo aberto para leitura + o Cache-Control que a RESPOSTA deve levar (o do tipo de conteúdo).
 */
public record FileDownload(StoredFile file, String cacheControl) {}
