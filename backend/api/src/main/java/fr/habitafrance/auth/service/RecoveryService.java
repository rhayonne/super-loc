package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClientContext;
import java.util.Optional;

/** POST /recover ("Mot de passe oublié"). */
public interface RecoveryService {
  /**
   * Sempre "sucesso" para quem chama (neutro). Só lança 429 por limite de envio (vale p/ qualquer
   * e-mail).
   */
  void recover(String email, Optional<String> redirectTo, ClientContext ctx);
}
