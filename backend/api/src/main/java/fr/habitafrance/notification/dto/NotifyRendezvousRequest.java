package fr.habitafrance.notification.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

public record NotifyRendezvousRequest(
    @JsonProperty("visiteId") Long visiteId, @JsonProperty("mailTo") String mailTo) {}
