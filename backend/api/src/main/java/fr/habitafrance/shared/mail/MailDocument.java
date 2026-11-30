package fr.habitafrance.shared.mail;

import fr.habitafrance.shared.model.Email;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Pattern;

/**
 * Monta um e-mail (HTML + texto) a partir de blocos. TODO valor dinâmico (nome, bien,
 * observação...) passa por {@link MailLayout#esc} aqui dentro: quem compõe nunca escreve HTML à
 * mão.
 */
public final class MailDocument {
  private static final Pattern LINK_HTTP = Pattern.compile("^https?://[^\\s\"'<>]+$");

  /** Pedaço de um parágrafo. */
  public sealed interface Span permits Text, Bold {}

  public record Text(String value) implements Span {}

  public record Bold(String value) implements Span {}

  public static Span text(String value) {
    return new Text(value);
  }

  public static Span bold(String value) {
    return new Bold(value);
  }

  private final String heading;
  private final StringBuilder html = new StringBuilder();
  private final StringBuilder plain = new StringBuilder();
  private final List<String[]> facts = new ArrayList<>();

  private MailDocument(String heading) {
    this.heading = heading;
  }

  public static MailDocument of(String heading) {
    return new MailDocument(heading);
  }

  public MailDocument greeting(String name) {
    String n = name == null ? "" : name.strip();
    String line = n.isEmpty() ? "Bonjour," : "Bonjour " + n + ",";
    html.append("<p>").append(MailLayout.esc(line)).append("</p>");
    plain.append(line).append("\n\n");
    return this;
  }

  public MailDocument paragraph(Span... spans) {
    html.append("<p>");
    for (Span s : spans) {
      switch (s) {
        case Text t -> {
          html.append(MailLayout.esc(t.value()));
          plain.append(t.value());
        }
        case Bold b -> {
          html.append("<strong>").append(MailLayout.esc(b.value())).append("</strong>");
          plain.append(b.value());
        }
      }
    }
    html.append("</p>");
    plain.append("\n\n");
    return this;
  }

  /** Linha « libellé : valeur » (omitida se o valor for vazio). */
  public MailDocument fact(String label, String value) {
    if (value != null && !value.isBlank()) {
      facts.add(new String[] {label, value.strip()});
    }
    return this;
  }

  public MailDocument note(String note) {
    html.append("<p style=\"color:#6b7280;font-size:13px\">")
        .append(MailLayout.esc(note))
        .append("</p>");
    plain.append(note).append("\n");
    return this;
  }

  /** Botão com link http(s); qualquer outro esquema (javascript:...) é ignorado. */
  public MailDocument button(String href, String label) {
    if (href != null && LINK_HTTP.matcher(href).matches()) {
      flushFacts();
      html.append(MailLayout.button(href, label));
      plain.append(label).append(" : ").append(href).append("\n\n");
    }
    return this;
  }

  public MailMessage build(Email to, String subject) {
    flushFacts();
    return new MailMessage(
        to,
        MailSubject.clean(subject),
        MailLayout.wrap(heading, html.toString()),
        plain.toString());
  }

  private void flushFacts() {
    if (facts.isEmpty()) {
      return;
    }
    html.append("<table style=\"border-collapse:collapse;margin:12px 0\">");
    for (String[] f : facts) {
      html.append("<tr><td style=\"padding:4px 12px 4px 0;color:#666\">")
          .append(MailLayout.esc(f[0]))
          .append("</td><td style=\"padding:4px 0\"><strong>")
          .append(MailLayout.esc(f[1]))
          .append("</strong></td></tr>");
      plain.append(f[0]).append(" : ").append(f[1]).append("\n");
    }
    html.append("</table>");
    plain.append("\n");
    facts.clear();
  }
}
