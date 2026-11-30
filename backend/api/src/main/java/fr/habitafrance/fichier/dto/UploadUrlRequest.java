package fr.habitafrance.fichier.dto;

/** « Quero enviar »: pasta lógica (a mesma que o app já usa), tipo e tamanho do arquivo. */
public record UploadUrlRequest(String folder, String contentType, long size) {}
