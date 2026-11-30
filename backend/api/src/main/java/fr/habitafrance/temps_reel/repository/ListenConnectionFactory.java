package fr.habitafrance.temps_reel.repository;

import java.sql.Connection;
import java.sql.SQLException;

/** Abre a conexão DEDICADA da escuta (fora do pool: o pool recicla e fecha conexões por idade). */
@FunctionalInterface
public interface ListenConnectionFactory {
  Connection open() throws SQLException;
}
