package fr.habitafrance.shared.mail;

import org.springframework.web.util.HtmlUtils;

/** Casca HTML comum dos e-mails (estilo inline). Todo valor dinâmico passa por {@link #esc}. */
public final class MailLayout {
  private MailLayout() {}

  public static String esc(String valor) {
    return HtmlUtils.htmlEscape(valor == null ? "" : valor, "UTF-8");
  }

  public static String wrap(String titre, String corpoHtml) {
    return "<!DOCTYPE html><html lang=\"fr\"><body style=\"margin:0;padding:24px;background:#f4f5f7;"
        + "font-family:Arial,Helvetica,sans-serif;color:#1f2933\">"
        + "<div style=\"max-width:560px;margin:0 auto;background:#ffffff;border-radius:8px;padding:32px\">"
        + "<h1 style=\"font-size:20px;margin:0 0 16px\">"
        + esc(titre)
        + "</h1>"
        + corpoHtml
        + "<p style=\"font-size:12px;color:#6b7280;margin-top:32px\">HabitaFrance</p>"
        + "</div></body></html>";
  }

  /** Botão de ação. O href é construído por nós (LinkFactory) e escapado como atributo. */
  public static String button(String href, String label) {
    return "<p style=\"margin:24px 0\"><a href=\""
        + esc(href)
        + "\" style=\"background:#1f4e5f;color:#ffffff;padding:12px 20px;border-radius:6px;"
        + "text-decoration:none;display:inline-block\">"
        + esc(label)
        + "</a></p>";
  }
}
