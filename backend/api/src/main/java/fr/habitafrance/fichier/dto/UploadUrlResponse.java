package fr.habitafrance.fichier.dto;

import java.util.Map;

/**
 * Onde fazer o PUT (URL já assinada), cabeçalhos obrigatórios, recibo para o commit e o nome final.
 */
public record UploadUrlResponse(
    String url,
    Map<String, String> headers,
    String ticket,
    String bucket,
    String path,
    int expiresIn) {}
