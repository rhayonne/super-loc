package fr.habitafrance.notification.dto;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * Mesma forma JSON das edge functions: {@code {sent, recipient?, smtpError?, skipped?, reason?}}.
 */
@JsonInclude(JsonInclude.Include.NON_NULL)
public record NotifyResponse(
    @JsonProperty("sent") boolean sent,
    @JsonProperty("recipient") String recipient,
    @JsonProperty("smtpError") String smtpError,
    @JsonProperty("skipped") String skipped,
    @JsonProperty("reason") String reason) {}
