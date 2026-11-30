package fr.habitafrance.invitation.dto;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;

/** {@code {userId?, emailSent, smtpError?}}. O link de ativação NUNCA vai aqui. */
@JsonInclude(JsonInclude.Include.NON_NULL)
public record InviteResponse(
    @JsonProperty("userId") String userId,
    @JsonProperty("emailSent") boolean emailSent,
    @JsonProperty("smtpError") String smtpError) {}
