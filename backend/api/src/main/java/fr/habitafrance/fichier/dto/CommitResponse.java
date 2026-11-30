package fr.habitafrance.fichier.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

/** Objeto publicado. {@code publicPath} só existe para fotos (prefixe com a base do gateway). */
@JsonInclude(JsonInclude.Include.NON_NULL)
public record CommitResponse(String bucket, String path, String publicPath) {}
