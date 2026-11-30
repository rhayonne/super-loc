package fr.habitafrance.notification.model;

import java.math.BigDecimal;
import java.util.Optional;
import java.util.regex.Pattern;

/**
 * Que peça uma linha de Recettes abre: quittance (aluguel quitado), recibo de pagamento (parcial)
 * ou recibo do depósito. Espelho da RPC {@code notify_quittance_disponible}.
 */
public enum QuittanceDocument {
  QUITTANCE("quittance"),
  RECU("recu"),
  DEPOT("depot");

  private static final Pattern DEPOT_NOTES =
      Pattern.compile("^d[ée]p[ôo]t de garantie", Pattern.CASE_INSENSITIVE);
  private static final BigDecimal TOLERANCIA = new BigDecimal("0.004");

  private final String code;

  QuittanceDocument(String code) {
    this.code = code;
  }

  public String code() {
    return code;
  }

  /** Vazio = a linha não dá direito a documento (reembolso, décompte, nada encaixado). */
  public static Optional<QuittanceDocument> of(RecetteContext r) {
    if (!"recevoir".equals(r.sens())) {
      return Optional.empty();
    }
    String notes = r.notes().strip();
    boolean depot = DEPOT_NOTES.matcher(notes).find();
    if (!depot && !notes.isEmpty()) {
      return Optional.empty();
    }
    boolean recebeuAlgo = r.montantRecu().filter(v -> v.signum() > 0).isPresent();
    boolean recu = "recu".equals(r.statut());
    if (!recu && !recebeuAlgo) {
      return Optional.empty();
    }
    if (depot) {
      return Optional.of(DEPOT);
    }
    boolean quitado =
        recu
            && r.montantRecu()
                .map(v -> v.compareTo(r.montant().subtract(TOLERANCIA)) >= 0)
                .orElse(true);
    return Optional.of(quitado ? QUITTANCE : RECU);
  }
}
