package fr.habitafrance.notification.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * {@code newOwnerRecipient}: destino do aviso de novo proprietaire (FORM_NEW_PROPRIETAIRE; vazio =
 * cai no super admin). {@code freshSignupMinutes}: janela em que uma inscrição é « recente ».
 */
@ConfigurationProperties("api.notify")
public record NotificationProperties(
    String newOwnerRecipient, @DefaultValue("15") int freshSignupMinutes) {}
