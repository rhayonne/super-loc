package fr.habitafrance.temps_reel.service;

import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.temps_reel.model.ByeFrame;
import fr.habitafrance.temps_reel.model.ChangeFrame;
import fr.habitafrance.temps_reel.model.ClientEvent;
import fr.habitafrance.temps_reel.model.CloseReason;
import fr.habitafrance.temps_reel.model.EventId;
import fr.habitafrance.temps_reel.model.Frame;
import fr.habitafrance.temps_reel.model.HeartbeatFrame;
import fr.habitafrance.temps_reel.model.ReadyFrame;
import fr.habitafrance.temps_reel.model.Resume;
import fr.habitafrance.temps_reel.model.ResyncFrame;
import fr.habitafrance.temps_reel.model.ResyncReason;
import fr.habitafrance.temps_reel.model.SessionRef;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Uma conexão SSE. O barramento só ENFILEIRA (nunca bloqueia); a thread da requisição é a única que
 * escreve, drenando a fila, mandando heartbeat e fechando no vencimento do token. Fila cheia =
 * cliente lento: descarta o que estava pendente e deixa UM resync (reler tudo é mais barato que
 * segurar memória ou atrasar os outros).
 */
public final class ConnectionPump implements Subscriber {
  private static final Duration PROBE_MAX = Duration.ofMillis(200);
  private final AuthenticatedPrincipal who;
  private final BlockingQueue<Frame> queue;
  private final Duration heartbeat;
  private final Duration probe;
  private final Clock clock;
  private final Object producers = new Object();
  private final AtomicReference<CloseReason> closing = new AtomicReference<>();

  public ConnectionPump(AuthenticatedPrincipal who, int capacity, Duration heartbeat, Clock clock) {
    this.who = who;
    this.queue = new ArrayBlockingQueue<>(capacity);
    this.heartbeat = heartbeat;
    this.probe =
        heartbeat.dividedBy(2).compareTo(PROBE_MAX) < 0 ? heartbeat.dividedBy(2) : PROBE_MAX;
    this.clock = clock;
  }

  @Override
  public UUID userId() {
    return who.userId();
  }

  public SessionRef sessionRef() {
    return new SessionRef(who.sessionId(), who.userId());
  }

  /** Motivo do fechamento já decidido (vazio = conexão viva). */
  public Optional<CloseReason> closing() {
    return Optional.ofNullable(closing.get());
  }

  @Override
  public void onChange(EventId id, ClientEvent event) {
    synchronized (producers) {
      if (closing.get() != null) {
        return;
      }
      if (!queue.offer(new ChangeFrame(id, event))) {
        replaceAll(new ResyncFrame(ResyncReason.OVERFLOW));
      }
    }
  }

  @Override
  public void onResync(ResyncReason reason) {
    synchronized (producers) {
      if (closing.get() == null) {
        replaceAll(new ResyncFrame(reason));
      }
    }
  }

  /** Pede o fechamento (revalidação de sessão, desligamento). O primeiro motivo vale. */
  public void close(CloseReason reason) {
    synchronized (producers) {
      if (closing.compareAndSet(null, reason)) {
        replaceAll(new ByeFrame(reason));
      }
    }
  }

  private void replaceAll(Frame frame) {
    queue.clear();
    queue.offer(frame);
  }

  /** Escreve até o fim da conexão. Bloqueia a thread (virtual) da requisição. */
  public void run(EventSink sink, Resume resume) {
    Instant expiresAt = who.expiresAt();
    try {
      sink.send(
          new ReadyFrame(
              resume, (int) Math.max(1, heartbeat.toSeconds()), expiresAt.getEpochSecond()));
      boolean probePending = false;
      while (true) {
        Duration left = Duration.between(clock.instant(), expiresAt);
        if (left.isNegative() || left.isZero()) {
          closing.compareAndSet(null, CloseReason.TOKEN_EXPIRED);
          sink.send(new ByeFrame(CloseReason.TOKEN_EXPIRED));
          return;
        }
        Duration base = probePending ? probe : heartbeat;
        boolean expiring = left.compareTo(base) <= 0;
        Frame frame = queue.poll((expiring ? left : base).toNanos(), TimeUnit.NANOSECONDS);
        if (frame == null) {
          if (expiring) {
            continue;
          }
          frame = new HeartbeatFrame();
          // Cliente que sumiu: a 1ª escrita depois do FIN só provoca o RST; é a 2ª que falha. Um
          // segundo
          // heartbeat curto logo em seguida libera a vaga em ~1 período (e não em 2).
          probePending = !probePending;
        } else {
          probePending = false; // qualquer escrita logo após o heartbeat já serve de sonda
        }
        sink.send(frame);
        if (frame.terminal()) {
          return;
        }
      }
    } catch (SinkClosedException e) {
      // o cliente foi embora: encerra em silêncio
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
    }
  }
}
