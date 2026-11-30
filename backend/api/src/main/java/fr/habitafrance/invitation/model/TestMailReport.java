package fr.habitafrance.invitation.model;

import java.time.Instant;
import java.util.Optional;

/** Resultado do envio de diagnóstico: o link é a RAIZ do app (demonstração, sem valor de auth). */
public record TestMailReport(
    boolean ok,
    String emailType,
    String recipient,
    String subject,
    String activationLink,
    boolean smtpConfigured,
    String requestedBy,
    long durationMs,
    Instant timestamp,
    Optional<String> smtpError) {}
