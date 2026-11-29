package fr.habitafrance.auth.model;

import fr.habitafrance.shared.model.Email;
import java.util.Optional;

/**
 * Conta convidada recém-criada (ou reconvidada) com o token de convite em claro (só vai por
 * e-mail).
 */
public record InvitedAccount(
    UserId id, Email email, Optional<String> fullName, OneTimeToken token, long ttlSeconds) {}
