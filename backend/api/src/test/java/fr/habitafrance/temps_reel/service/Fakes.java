package fr.habitafrance.temps_reel.service;

import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.temps_reel.model.Audience;
import fr.habitafrance.temps_reel.model.ClientEvent;
import fr.habitafrance.temps_reel.model.Entite;
import fr.habitafrance.temps_reel.model.EventId;
import fr.habitafrance.temps_reel.model.Frame;
import fr.habitafrance.temps_reel.model.Operation;
import fr.habitafrance.temps_reel.model.RealtimeEvent;
import fr.habitafrance.temps_reel.model.ResyncReason;
import fr.habitafrance.temps_reel.model.SessionRef;
import fr.habitafrance.temps_reel.repository.SessionStatusRepository;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.function.Predicate;

/** Dublês de teste do tempo real (sem Mockito: comportamento explícito e observável). */
final class Fakes {
  private Fakes() {}

  static RealtimeEvent event(Entite e, long id, UUID... to) {
    return new RealtimeEvent(e, Operation.INSERT, id, Audience.of(to));
  }

  static AuthenticatedPrincipal who(UUID user, UUID session, Instant exp) {
    return new AuthenticatedPrincipal(user, session, exp);
  }

  /** Assinante que só anota o que recebe. */
  static class Recorder implements Subscriber {
    final UUID user;
    final List<String> log = new CopyOnWriteArrayList<>();

    Recorder(UUID user) {
      this.user = user;
    }

    @Override
    public UUID userId() {
      return user;
    }

    @Override
    public void onChange(EventId id, ClientEvent event) {
      log.add("change:" + id + ":" + event.entite().table() + ":" + event.rowId());
    }

    @Override
    public void onResync(ResyncReason reason) {
      log.add("resync:" + reason.code());
    }
  }

  /** Destino que anota os quadros; opcionalmente falha depois de N quadros (cliente que sumiu). */
  static class RecordingSink implements EventSink {
    final List<Frame> frames = new CopyOnWriteArrayList<>();
    volatile int failAfter = Integer.MAX_VALUE;

    @Override
    public void send(Frame frame) {
      if (frames.size() >= failAfter) {
        throw new SinkClosedException();
      }
      frames.add(frame);
    }

    List<String> wires() {
      List<String> out = new ArrayList<>();
      frames.forEach(f -> out.add(f.toWire()));
      return out;
    }
  }

  /** Repositório de sessões: as válidas são as que o predicado aceita. */
  static final class FakeSessions implements SessionStatusRepository {
    volatile Predicate<SessionRef> valid = r -> true;
    volatile RuntimeException failure;
    final List<Integer> batches = new CopyOnWriteArrayList<>();

    @Override
    public Set<UUID> stillValid(Collection<SessionRef> refs) {
      batches.add(refs.size());
      if (failure != null) {
        throw failure;
      }
      Set<UUID> ok = new java.util.HashSet<>();
      refs.stream().filter(valid).forEach(r -> ok.add(r.session()));
      return ok;
    }
  }
}
