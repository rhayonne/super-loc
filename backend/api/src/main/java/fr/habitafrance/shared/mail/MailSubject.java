package fr.habitafrance.shared.mail;

/**
 * Assunto de e-mail montado com nomes digitados por usuários: sem quebra de linha (injeção de
 * cabeçalho) e com tamanho limitado.
 */
public final class MailSubject {
  private static final int MAX = 200;

  private MailSubject() {}

  public static String clean(String value) {
    String s =
        value == null
            ? ""
            : value.replaceAll("[\\r\\n\\u2028\\u2029]+", " ").replaceAll("[<>]", "").strip();
    return s.length() > MAX ? s.substring(0, MAX) : s;
  }
}
