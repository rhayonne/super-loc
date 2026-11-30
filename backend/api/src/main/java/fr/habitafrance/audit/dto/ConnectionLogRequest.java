package fr.habitafrance.audit.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

public record ConnectionLogRequest(@JsonProperty("timezone") String timezone) {}
