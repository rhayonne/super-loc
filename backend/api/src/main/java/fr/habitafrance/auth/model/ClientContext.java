package fr.habitafrance.auth.model;

/**
 * De onde vem a requisição (para auditoria e limite de taxa). IP e UA são dados pessoais: só vão ao
 * banco.
 */
public record ClientContext(String ip, String userAgent) {
  public static ClientContext unknown() {
    return new ClientContext(null, null);
  }
}
