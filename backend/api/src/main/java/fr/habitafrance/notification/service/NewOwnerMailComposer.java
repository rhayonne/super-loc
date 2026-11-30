package fr.habitafrance.notification.service;

import static fr.habitafrance.shared.mail.MailDocument.bold;
import static fr.habitafrance.shared.mail.MailDocument.text;

import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.shared.mail.MailDocument;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import org.springframework.stereotype.Component;

/** Aviso à administração: novo proprietaire aguardando ativação (dados lidos da CONTA). */
@Component
public class NewOwnerMailComposer {
  public MailMessage compose(Email to, Profil conta, String note) {
    String nome = conta.fullName().isBlank() ? conta.email() : conta.fullName();
    return MailDocument.of("Nouvelle demande de compte Propriétaire")
        .paragraph(
            bold("Opération :"), text(" nouveau compte propriétaire — en attente d'activation."))
        .fact("Nom complet", conta.fullName().isBlank() ? "—" : conta.fullName())
        .fact("E-mail", conta.email())
        .fact("Téléphone", conta.phone().isBlank() ? "—" : conta.phone())
        .fact("Message", note)
        .paragraph(
            text(
                "Connectez-vous au panel d'administration (Utilisateurs) pour activer ce compte."
                    + " L'intéressé recevra l'e-mail d'activation depuis sa fiche."))
        .build(to, "[Nouveau compte propriétaire] " + nome);
  }
}
