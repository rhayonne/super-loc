package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClientContext;
import java.util.Map;
import java.util.Optional;

/**
 * POST /signup — cadastro público NEUTRO e SEM SENHA: recebe só o e-mail (e a metadata permitida).
 * Nada é devolvido que distinga « e-mail novo » de « e-mail já cadastrado » (nem o corpo, nem o
 * tempo). A senha só nasce depois que o dono da caixa abre o link de confirmação ({@link
 * PasswordSetService}); quem já tem conta recebe um e-mail diferente (« vous avez déjà un compte »,
 * sem link).
 */
public interface SignupService {
  void signup(
      String email, Map<String, String> meta, Optional<String> redirectTo, ClientContext ctx);
}
