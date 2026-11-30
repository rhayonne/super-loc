package fr.habitafrance.compte.model;

/** Tipo de conta ({@code User_Types_Reference.code}). Desconhecido = sem nenhum privilégio. */
public enum TypeCompte {
  LOCATAIRE("locataire", false, false, false),
  PROPRIETAIRE("proprietaire", true, false, false),
  ADMIN_GROUPE("admin_groupe", true, true, false),
  SUPER_ADMIN("super_admin", true, true, true),
  ADMIN_SYSTEME("admin_systeme", false, false, true),
  INCONNU("", false, false, false);

  private final String code;
  private final boolean gestionnaire;
  private final boolean administrateur;
  private final boolean plateforme;

  TypeCompte(String code, boolean gestionnaire, boolean administrateur, boolean plateforme) {
    this.code = code;
    this.gestionnaire = gestionnaire;
    this.administrateur = administrateur;
    this.plateforme = plateforme;
  }

  public String code() {
    return code;
  }

  /** Pode criar/convidar contas de locataires (proprietaire, admin_groupe, super_admin). */
  public boolean isGestionnaire() {
    return gestionnaire;
  }

  /** Administra contas de outros (admin_groupe só na sua entreprise; super_admin em todas). */
  public boolean isAdministrateur() {
    return administrateur;
  }

  /** Administração da plataforma: ativa contas de proprietaires (super_admin, admin_systeme). */
  public boolean isPlateforme() {
    return plateforme;
  }

  public static TypeCompte fromCode(String code) {
    for (TypeCompte t : values()) {
      if (t != INCONNU && t.code.equals(code)) {
        return t;
      }
    }
    return INCONNU;
  }
}
