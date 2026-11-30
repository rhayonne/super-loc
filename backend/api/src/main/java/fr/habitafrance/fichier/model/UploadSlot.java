package fr.habitafrance.fichier.model;

import java.util.Map;

/**
 * Resposta de « quero enviar »: onde fazer o PUT, com quais cabeçalhos, e o recibo para o commit.
 */
public record UploadSlot(
    String url,
    Map<String, String> headers,
    String ticket,
    BucketName bucket,
    String path,
    int expiresInSeconds) {}
