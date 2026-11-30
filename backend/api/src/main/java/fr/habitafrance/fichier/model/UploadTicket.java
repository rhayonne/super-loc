package fr.habitafrance.fichier.model;

import java.time.Instant;
import java.util.UUID;

/**
 * Recibo ASSINADO (HMAC) de um upload autorizado: amarra quem pediu, o destino FINAL decidido pelo
 * servidor, a chave de staging, o tipo e o tamanho declarados. Sem estado no servidor: o commit só
 * confia no que ele mesmo assinou.
 */
public record UploadTicket(
    UUID owner,
    StorageObject target,
    String incomingKey,
    FileType type,
    long size,
    Instant expiresAt) {}
