package fr.habitafrance.auth.model;

/**
 * O que o banco encontrou ao cadastrar um e-mail (nunca sai do backend: a resposta HTTP é neutra).
 */
public enum SignupStatus {
  /** Conta nova, sem senha e sem e-mail confirmado: enviar o link de confirmação. */
  CREATED,
  /** Existe mas ainda SEM senha: reemitir o link (o anterior morre). */
  PENDING,
  /** Já tem senha (ou está banida): só o aviso « vous avez déjà un compte », sem link. */
  EXISTING
}
