package fr.habitafrance.notification.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

public record NotifyActivationRequest(@JsonProperty("targetUserId") String targetUserId) {}
