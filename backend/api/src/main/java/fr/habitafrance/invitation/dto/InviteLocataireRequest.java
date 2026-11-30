package fr.habitafrance.invitation.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

/** Corpo único da rota (create/resend/del/test), chaves camelCase como nas edge functions. */
public record InviteLocataireRequest(
    @JsonProperty("fullName") String fullName,
    @JsonProperty("email") String email,
    @JsonProperty("phone") String phone,
    @JsonProperty("dateOfBirth") String dateOfBirth,
    @JsonProperty("proprietaireId") String proprietaireId,
    @JsonProperty("resend") Boolean resend,
    @JsonProperty("del") Boolean del,
    @JsonProperty("userId") String userId,
    @JsonProperty("redirectTo") String redirectTo,
    @JsonProperty("mailTo") String mailTo,
    @JsonProperty("test") Boolean test,
    @JsonProperty("emailType") String emailType,
    @JsonProperty("immeubleNom") String immeubleNom,
    @JsonProperty("chambreNom") String chambreNom,
    @JsonProperty("dateEntree") String dateEntree) {}
