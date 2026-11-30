package fr.habitafrance.invitation.model;

import java.util.Optional;

/** Modo « test » (diagnóstico do super admin): não cria conta nem gera token. */
public record TestMailRequest(
    Optional<String> email,
    Optional<String> mailTo,
    Optional<String> fullName,
    Optional<String> emailType,
    Optional<String> immeubleNom,
    Optional<String> chambreNom,
    Optional<String> dateEntree,
    Optional<String> redirectTo) {}
