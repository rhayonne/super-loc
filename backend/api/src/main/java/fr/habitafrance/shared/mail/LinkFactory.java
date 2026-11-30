package fr.habitafrance.shared.mail;

import fr.habitafrance.shared.config.AppProperties;
import java.net.URI;
import java.net.URISyntaxException;
import java.util.Optional;
import java.util.Set;

/**
 * Monta o link do e-mail: {@code <base>?ott=<token>&k=<kind>}. A base é o {@code redirect_to} SÓ se
 * a origem estiver na lista permitida (senão um chamador desviaria o link para um domínio dele).
 */
public class LinkFactory {
  private final String appUrl;
  private final Set<String> origensPermitidas;

  public LinkFactory(AppProperties props) {
    this.appUrl = props.appUrl();
    java.util.HashSet<String> origens = new java.util.HashSet<>(props.allowedOrigins());
    origens.add(props.appUrl());
    this.origensPermitidas =
        Set.copyOf(origens.stream().map(LinkFactory::origemDe).flatMap(Optional::stream).toList());
  }

  /**
   * Raiz do app (origem permitida); sem token: serve ao e-mail de DIAGNÓSTICO (link de
   * demonstração).
   */
  public String root(Optional<String> redirectTo) {
    return redirectTo.flatMap(this::sanitiza).orElseGet(() -> normaliza(appUrl));
  }

  public String build(Optional<String> redirectTo, String token, String kind) {
    String base = redirectTo.flatMap(this::sanitiza).orElseGet(() -> normaliza(appUrl));
    String sep = base.contains("?") ? "&" : "?";
    return base + sep + "ott=" + token + "&k=" + kind;
  }

  private Optional<String> sanitiza(String candidato) {
    try {
      URI u = new URI(candidato.strip());
      if (u.getScheme() == null || u.getRawUserInfo() != null || u.getHost() == null) {
        return Optional.empty();
      }
      Optional<String> origem = origemDe(candidato);
      if (origem.isEmpty() || !origensPermitidas.contains(origem.get())) {
        return Optional.empty();
      }
      String caminho = u.getRawPath() == null || u.getRawPath().isEmpty() ? "/" : u.getRawPath();
      String query = u.getRawQuery() == null ? "" : "?" + u.getRawQuery();
      return Optional.of(origem.get() + caminho + query);
    } catch (URISyntaxException e) {
      return Optional.empty();
    }
  }

  private String normaliza(String url) {
    return sanitiza(url).orElse(url.endsWith("/") ? url : url + "/");
  }

  private static Optional<String> origemDe(String url) {
    try {
      URI u = new URI(url.strip());
      String esquema = u.getScheme();
      if (esquema == null
          || u.getHost() == null
          || !(esquema.equals("http") || esquema.equals("https"))) {
        return Optional.empty();
      }
      return Optional.of(
          esquema + "://" + u.getHost() + (u.getPort() == -1 ? "" : ":" + u.getPort()));
    } catch (URISyntaxException e) {
      return Optional.empty();
    }
  }
}
