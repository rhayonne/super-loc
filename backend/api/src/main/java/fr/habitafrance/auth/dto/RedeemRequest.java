package fr.habitafrance.auth.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/** POST /redeem: {@code kind} é opcional (invite | recovery | confirmation). */
public record RedeemRequest(@NotBlank @Size(max = 512) String token, @Size(max = 32) String kind) {}
