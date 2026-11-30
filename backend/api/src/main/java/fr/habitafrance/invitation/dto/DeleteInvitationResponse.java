package fr.habitafrance.invitation.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

public record DeleteInvitationResponse(@JsonProperty("deleted") boolean deleted) {}
