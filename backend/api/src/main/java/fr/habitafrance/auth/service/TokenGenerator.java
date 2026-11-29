package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.RefreshToken;

/** Porta: aleatoriedade criptográfica (substituível nos testes por uma sequência previsível). */
public interface TokenGenerator {
  RefreshToken newRefreshToken();

  OneTimeToken newOneTimeToken();

  /** Senha aleatória que ninguém conhece (conta convidada: o dono a define ao ativar o link). */
  ClearPassword randomPassword();
}
