package fr.habitafrance.auth.service;

import fr.habitafrance.auth.config.PurgeProperties;
import fr.habitafrance.auth.repository.AccountPurgeRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;

/**
 * Repete lotes enquanto vierem cheios (a fila pode ser maior que um lote), com teto de rodadas por
 * execução (nunca um laço sem fim). Cada chamada ao banco é uma instrução autocommit; o log traz só
 * a contagem — nenhum e-mail, id ou metadado de conta.
 */
@Service
public class DefaultUnconfirmedAccountPurge implements UnconfirmedAccountPurge {
  /** Teto de lotes por execução: 20 x 500 = 10 000 contas por rodada. */
  static final int MAX_ROUNDS = 20;

  private static final Logger LOG = LoggerFactory.getLogger(DefaultUnconfirmedAccountPurge.class);

  private final AccountPurgeRepository repo;
  private final PurgeProperties props;

  public DefaultUnconfirmedAccountPurge(AccountPurgeRepository repo, PurgeProperties props) {
    this.repo = repo;
    this.props = props;
  }

  @Override
  public int purge() {
    int total = 0;
    for (int round = 0; round < MAX_ROUNDS; round++) {
      int removidas = repo.purgeUnconfirmed(props.olderThan(), props.batchSize());
      total += removidas;
      if (removidas < props.batchSize()) {
        break;
      }
    }
    LOG.info("purga de contas nunca confirmadas: {} removida(s)", total);
    return total;
  }
}
