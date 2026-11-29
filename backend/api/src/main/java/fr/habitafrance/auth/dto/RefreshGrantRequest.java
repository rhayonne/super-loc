package fr.habitafrance.auth.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record RefreshGrantRequest(@NotBlank @Size(max = 512) String refreshToken) {}
