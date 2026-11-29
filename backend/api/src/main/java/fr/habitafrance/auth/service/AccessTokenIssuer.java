package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.IssuedAccess;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.shared.model.Email;

/** Porta: emite o JWT de acesso (HS256). Só claims do contrato § 16.2, nunca metadata editável. */
public interface AccessTokenIssuer {
  IssuedAccess issue(UserId user, SessionId session, Email email);
}
