package fr.habitafrance.audit.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

public record SignatureAuditResponse(
    @JsonProperty("ok") boolean ok, @JsonProperty("documentHash") String documentHash) {}
