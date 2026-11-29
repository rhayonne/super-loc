package fr.habitafrance.auth.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

public record PasswordGrantRequest(
    @NotNull @Size(max = 320) String email, @NotNull @Size(max = 1024) String password) {}
