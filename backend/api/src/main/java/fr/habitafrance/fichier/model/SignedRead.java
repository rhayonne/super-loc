package fr.habitafrance.fichier.model;

/** URL de leitura pré-assinada e sua validade. */
public record SignedRead(String url, int expiresInSeconds) {}
