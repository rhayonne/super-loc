package fr.habitafrance.invitation.dto;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * Mesma forma do modo {@code test} da edge function (exibida como JSON no painel de manutenção).
 */
@JsonInclude(JsonInclude.Include.NON_NULL)
public record TestMailResponse(
    @JsonProperty("ok") boolean ok,
    @JsonProperty("test") boolean test,
    @JsonProperty("emailType") String emailType,
    @JsonProperty("recipient") String recipient,
    @JsonProperty("subject") String subject,
    @JsonProperty("activationLink") String activationLink,
    @JsonProperty("activationLinkIsPlaceholder") boolean activationLinkIsPlaceholder,
    @JsonProperty("smtpConfigured") boolean smtpConfigured,
    @JsonProperty("requestedBy") String requestedBy,
    @JsonProperty("durationMs") long durationMs,
    @JsonProperty("timestamp") String timestamp,
    @JsonProperty("smtpError") String smtpError) {}
