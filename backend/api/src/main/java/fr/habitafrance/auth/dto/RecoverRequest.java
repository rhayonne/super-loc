package fr.habitafrance.auth.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

public record RecoverRequest(@NotNull @Size(max = 320) String email) {}
