package fr.habitafrance.auth.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.util.Map;

/** POST /signup. Campos extras do cliente (PKCE, gotrue_meta_security) são ignorados. */
public record SignupRequest(
    @NotNull @Size(max = 320) String email,
    @NotNull @Size(max = 1024) String password,
    Map<String, Object> data) {}
