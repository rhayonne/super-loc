package fr.habitafrance.auth.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

/** POST /password/set: a primeira senha (só com a sessão limitada do link de confirmação). */
public record PasswordSetRequest(@NotNull @Size(max = 1024) String password) {}
