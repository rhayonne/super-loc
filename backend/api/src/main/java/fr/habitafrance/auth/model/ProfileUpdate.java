package fr.habitafrance.auth.model;

import java.util.Map;

/**
 * PUT /user: {@code data} (só exibição) e se o cliente tentou também trocar senha/e-mail
 * (recusado).
 */
public record ProfileUpdate(
    Map<String, String> data, boolean passwordRequested, boolean emailRequested) {
  public ProfileUpdate {
    data = Map.copyOf(data);
  }
}
