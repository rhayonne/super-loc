package fr.habitafrance.fichier.model;

/** Metadados de um objeto no armazenamento (HEAD). */
public record StoredMeta(long size, String contentType) {}
