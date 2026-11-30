package fr.habitafrance.notification.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

public record SendQuittanceRequest(
    @JsonProperty("recetteId") Long recetteId, @JsonProperty("mailTo") String mailTo) {}
