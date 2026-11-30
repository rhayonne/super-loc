package fr.habitafrance.invitation.service;

import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import org.springframework.stereotype.Component;

/**
 * Autorização do {@code invite-locataire} (classe pura, 100 % testada): quem convida, quem reenvia
 * o link a quem, quem pode anular um convite e quem usa o modo diagnóstico.
 */
@Component
public class InvitationPolicy {

  /** Autenticado, ATIVO (proprietaire recém-inscrito, ainda em espera, não convida) e gestor. */
  public void requireManager(Appelant caller) {
    if (!caller.isActive()) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Compte inactif.");
    }
    if (!caller.type().isGestionnaire()) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Action réservée aux gestionnaires de comptes.");
    }
  }

  public void requireSuperAdmin(Appelant caller) {
    if (caller.type() != TypeCompte.SUPER_ADMIN || !caller.isActive()) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Réservé au super admin.");
    }
  }

  /**
   * Reenvio / redefinição: super_admin em qualquer conta; admin_groupe nos membros (locataire ou
   * proprietaire) da SUA entreprise ou em locataire pendente que ele próprio convidou; proprietaire
   * só em locataire pendente que ele convidou (nunca reinicia a senha de quem já ativou).
   */
  public void requireMayResend(Appelant caller, Profil target, boolean pending) {
    boolean self = target.id().equals(caller.id());
    if (self || !allowedToResend(caller, target, pending)) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Vous n'avez pas autorité sur ce compte.");
    }
  }

  private boolean allowedToResend(Appelant caller, Profil target, boolean pending) {
    boolean inviter = target.invitedBy().filter(caller.id()::equals).isPresent();
    boolean pendingInvitee = inviter && pending && target.type() == TypeCompte.LOCATAIRE;
    return switch (caller.type()) {
      case SUPER_ADMIN -> true;
      case ADMIN_GROUPE -> sameCompany(caller, target) || pendingInvitee;
      case PROPRIETAIRE -> pendingInvitee;
      default -> false;
    };
  }

  /**
   * Anular convite: super_admin, admin da mesma entreprise ou o bailleur que convidou o locataire.
   */
  public void requireMayDeleteInvitation(Appelant caller, Profil target) {
    boolean inviter =
        target.invitedBy().filter(caller.id()::equals).isPresent()
            && target.type() == TypeCompte.LOCATAIRE;
    boolean allowed =
        caller.type() == TypeCompte.SUPER_ADMIN
            || (caller.type() == TypeCompte.ADMIN_GROUPE && sameCompany(caller, target))
            || inviter;
    if (!allowed || target.id().equals(caller.id())) {
      throw new ApiException(
          ErrorCode.FORBIDDEN,
          "Vous ne pouvez supprimer que les invitations que vous avez émises.");
    }
  }

  private static boolean sameCompany(Appelant caller, Profil target) {
    return caller.profil().filter(p -> p.sameEntrepriseAs(target)).isPresent()
        && (target.type() == TypeCompte.LOCATAIRE || target.type() == TypeCompte.PROPRIETAIRE);
  }
}
