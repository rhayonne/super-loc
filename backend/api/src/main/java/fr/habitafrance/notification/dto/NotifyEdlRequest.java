package fr.habitafrance.notification.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

public record NotifyEdlRequest(
    @JsonProperty("edlId") Long edlId,
    @JsonProperty("event") String event,
    @JsonProperty("locataireNom") String locataireNom,
    @JsonProperty("mailTo") String mailTo,
    @JsonProperty("comodo") String comodo,
    @JsonProperty("texte") String texte) {}
