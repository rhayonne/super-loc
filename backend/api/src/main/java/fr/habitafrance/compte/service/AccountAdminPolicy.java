package fr.habitafrance.compte.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.util.Optional;
import org.springframework.stereotype.Component;

/**
 * Quem pode ban/unban/redefinir senha de quem (regras do {@code manage-user-auth}). Classe pura:
 * nenhuma I/O, 100 % testada.
 */
@Component
public class AccountAdminPolicy {

  /** Lança 403 se o chamador não puder agir sobre o alvo. */
  public void authorize(Appelant caller, UserId targetId, Optional<Profil> target) {
    if (caller.profil().isEmpty()) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Profil introuvable");
    }
    // Conta desativada guarda um JWT válido até expirar: precisa estar ATIVA.
    if (!caller.isActive() || !caller.type().isAdministrateur()) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Interdit");
    }
    if (targetId.equals(caller.id())) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Action impossible sur votre propre compte.");
    }
    if (caller.type() == TypeCompte.ADMIN_GROUPE && !inScopeOfGroupAdmin(caller, target)) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Interdit — utilisateur hors de votre périmètre");
    }
  }

  /** Admin de grupo: só locatários/proprietários da SUA entreprise — nunca outro administrador. */
  private static boolean inScopeOfGroupAdmin(Appelant caller, Optional<Profil> target) {
    Profil me = caller.profil().orElseThrow();
    return target.filter(me::sameEntrepriseAs).map(Profil::type).stream()
        .anyMatch(t -> t == TypeCompte.LOCATAIRE || t == TypeCompte.PROPRIETAIRE);
  }
}
