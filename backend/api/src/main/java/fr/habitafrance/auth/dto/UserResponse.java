package fr.habitafrance.auth.dto;

import java.util.List;
import java.util.Map;

/** Objeto {@code user} do GoTrue (campos que o {@code User.fromJson} do gotrue-dart lê). */
public record UserResponse(
    String id,
    String aud,
    String role,
    String email,
    String emailConfirmedAt,
    String confirmedAt,
    String phone,
    String lastSignInAt,
    Map<String, Object> appMetadata,
    Map<String, Object> userMetadata,
    List<Object> identities,
    String createdAt,
    String updatedAt,
    boolean isAnonymous) {}
