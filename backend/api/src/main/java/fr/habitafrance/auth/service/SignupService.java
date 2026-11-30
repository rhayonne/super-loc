package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import java.util.Map;
import java.util.Optional;

/**
 * POST /signup — cadastro público NEUTRO: nada é devolvido que distinga « e-mail novo » de « e-mail
 * já cadastrado » (nem o corpo, nem o tempo). O e-mail é confirmado por um link de uso único ANTES
 * do primeiro login; quem já tem conta recebe um e-mail diferente (« vous avez déjà un compte »).
 */
public interface SignupService {
  void signup(
      String email,
      ClearPassword password,
      Map<String, String> meta,
      Optional<String> redirectTo,
      ClientContext ctx);
}
