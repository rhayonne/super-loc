package fr.habitafrance.audit.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

public record SignatureAuditRequest(
    @JsonProperty("edlId") Long edlId,
    @JsonProperty("documentType") String documentType,
    @JsonProperty("role") String role) {}
