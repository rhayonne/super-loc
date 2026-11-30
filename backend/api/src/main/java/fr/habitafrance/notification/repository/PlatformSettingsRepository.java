package fr.habitafrance.notification.repository;

import java.util.Optional;

/** Configurações de e-mail da plataforma (somente leitura, por funções {@code app_fn}). */
public interface PlatformSettingsRepository {
  Optional<String> newAccountsEmail();

  Optional<String> supportEmail();

  Optional<String> superAdminEmail();
}
