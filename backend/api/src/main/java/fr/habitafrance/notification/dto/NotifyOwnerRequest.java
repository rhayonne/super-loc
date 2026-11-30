package fr.habitafrance.notification.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

public record NotifyOwnerRequest(
    @JsonProperty("email") String email, @JsonProperty("note") String note) {}
