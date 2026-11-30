package fr.habitafrance.notification.model;

import java.time.Instant;

/** Rendez-vous da agenda para compor o e-mail de convite. */
public record VisiteContext(
    String typeVisite,
    String nomVisiteur,
    String inviteEmail,
    String inviteNom,
    String locataireEmail,
    String ownerFullName,
    String immeubleName,
    String immeubleAddress,
    Instant heureDebut,
    Instant heureFin,
    String notes) {}
