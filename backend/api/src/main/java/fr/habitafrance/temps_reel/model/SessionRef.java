package fr.habitafrance.temps_reel.model;

import java.util.UUID;

/** Uma sessão aberta (sessão + dono), para a revalidação em lote. */
public record SessionRef(UUID session, UUID user) {}
