package fr.habitafrance.notification.model;

import java.util.Optional;

/** Pedido de notify-edl: nenhum destinatário vem do corpo (só texto livre, sempre escapado). */
public record EdlNotice(
    long edlId,
    EdlEvent event,
    Optional<String> locataireNom,
    Optional<String> mailTo,
    Optional<String> comodo,
    Optional<String> texte) {}
