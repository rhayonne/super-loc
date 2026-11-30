package fr.habitafrance.auth.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.util.Map;

/**
 * POST /signup: SÓ o e-mail e a metadata permitida. Qualquer outro campo do cliente ({@code
 * password}, PKCE, gotrue_meta_security…) é descartado na desserialização: uma senha enviada aqui
 * nunca é lida, calculada, gravada nem registrada (a senha só nasce em POST /password/set, depois
 * de confirmar o e-mail).
 */
public record SignupRequest(@NotNull @Size(max = 320) String email, Map<String, Object> data) {}
