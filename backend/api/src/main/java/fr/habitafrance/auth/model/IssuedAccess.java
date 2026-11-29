package fr.habitafrance.auth.model;

/** JWT de acesso emitido, com a validade em segundos e o instante de expiração (epoch s). */
public record IssuedAccess(AccessToken token, long expiresIn, long expiresAt) {}
