package fr.habitafrance.temps_reel.service;

import fr.habitafrance.temps_reel.model.ClientEvent;
import fr.habitafrance.temps_reel.model.EventId;
import fr.habitafrance.temps_reel.model.RealtimeEvent;
import fr.habitafrance.temps_reel.model.Resume;
import fr.habitafrance.temps_reel.model.ResyncReason;
import java.util.ArrayDeque;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArraySet;
import java.util.function.Supplier;

/**
 * Índice {@code usuário -> assinantes}: publicar custa O(destinatários do evento), nunca
 * O(conexões), e ninguém fora da audiência é sequer consultado. Um anel pequeno guarda os últimos
 * eventos para retomar o {@code Last-Event-ID} (a reconexão a cada vencimento do token não vira «
 * reler tudo »).
 */
public final class DefaultEventBus implements EventBus {
  private record Entry(long sequence, RealtimeEvent event) {}

  private final int replayCapacity;
  private final Supplier<String> epochs;
  private final Object lock = new Object();
  private final ArrayDeque<Entry> log = new ArrayDeque<>();
  private final ConcurrentHashMap<UUID, CopyOnWriteArraySet<Subscriber>> byUser =
      new ConcurrentHashMap<>();
  private String epoch;
  private long sequence;

  public DefaultEventBus(int replayCapacity, Supplier<String> epochs) {
    this.replayCapacity = Math.max(0, replayCapacity);
    this.epochs = epochs;
    this.epoch = epochs.get();
  }

  @Override
  public Subscription subscribe(Subscriber subscriber, Optional<EventId> after) {
    Resume resume = Resume.FRESH;
    synchronized (lock) {
      // replay + registro sob o MESMO lock que publish(): nenhum evento se perde ou repete entre os
      // dois
      if (after.isPresent()) {
        EventId cursor = after.get();
        if (resumable(cursor)) {
          resume = Resume.RESUMED;
          replay(subscriber, cursor.sequence());
        } else {
          resume = Resume.LOST;
          subscriber.onResync(ResyncReason.CURSOR_EXPIRED);
        }
      }
      byUser.computeIfAbsent(subscriber.userId(), k -> new CopyOnWriteArraySet<>()).add(subscriber);
    }
    return new Handle(subscriber, resume);
  }

  @Override
  public void publish(RealtimeEvent event) {
    synchronized (lock) {
      sequence++;
      if (replayCapacity > 0) {
        log.addLast(new Entry(sequence, event));
        while (log.size() > replayCapacity) {
          log.removeFirst();
        }
      }
      EventId id = new EventId(epoch, sequence);
      ClientEvent client = event.forClient();
      for (UUID user : event.audience().members()) {
        CopyOnWriteArraySet<Subscriber> subs = byUser.get(user);
        if (subs != null) {
          for (Subscriber s : subs) {
            deliver(s, id, client);
          }
        }
      }
    }
  }

  @Override
  public void sourceLost() {
    synchronized (lock) {
      epoch = epochs.get();
      sequence = 0;
      log.clear();
      for (CopyOnWriteArraySet<Subscriber> subs : byUser.values()) {
        for (Subscriber s : subs) {
          try {
            s.onResync(ResyncReason.SOURCE_LOST);
          } catch (RuntimeException e) {
            // um assinante ruim não impede os demais
          }
        }
      }
    }
  }

  /** O cursor ainda é da época atual e nada que veio depois dele saiu do anel. */
  private boolean resumable(EventId cursor) {
    if (!cursor.epoch().equals(epoch) || cursor.sequence() > sequence) {
      return false;
    }
    return cursor.sequence() == sequence
        || (!log.isEmpty() && log.peekFirst().sequence() <= cursor.sequence() + 1);
  }

  private void replay(Subscriber subscriber, long after) {
    for (Entry entry : log) {
      if (entry.sequence() > after && entry.event().audience().contains(subscriber.userId())) {
        deliver(subscriber, new EventId(epoch, entry.sequence()), entry.event().forClient());
      }
    }
  }

  private static void deliver(Subscriber s, EventId id, ClientEvent event) {
    try {
      s.onChange(id, event);
    } catch (RuntimeException e) {
      // um assinante ruim não impede os demais
    }
  }

  /** Assinantes registrados (observabilidade/testes). */
  public int subscribers() {
    return byUser.values().stream().mapToInt(CopyOnWriteArraySet::size).sum();
  }

  /** Eventos guardados no anel (limitado). */
  public int retained() {
    synchronized (lock) {
      return log.size();
    }
  }

  public String epoch() {
    synchronized (lock) {
      return epoch;
    }
  }

  private final class Handle implements Subscription {
    private final Subscriber subscriber;
    private final Resume resume;

    Handle(Subscriber subscriber, Resume resume) {
      this.subscriber = subscriber;
      this.resume = resume;
    }

    @Override
    public Resume resume() {
      return resume;
    }

    @Override
    public void close() {
      byUser.computeIfPresent(
          subscriber.userId(),
          (user, subs) -> {
            subs.remove(subscriber);
            return subs.isEmpty() ? null : subs;
          });
    }
  }
}
