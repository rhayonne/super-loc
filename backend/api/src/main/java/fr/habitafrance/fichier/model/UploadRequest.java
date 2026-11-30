package fr.habitafrance.fichier.model;

/** O que o cliente pede: a pasta lógica, o tipo e o tamanho do arquivo que vai enviar. */
public record UploadRequest(String folder, String contentType, long size) {}
