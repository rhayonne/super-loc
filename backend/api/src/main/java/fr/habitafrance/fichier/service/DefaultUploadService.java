package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.config.StorageProperties;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileType;
import fr.habitafrance.fichier.model.InvalidObjectPathException;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.model.StoredMeta;
import fr.habitafrance.fichier.model.UploadDestination;
import fr.habitafrance.fichier.model.UploadRequest;
import fr.habitafrance.fichier.model.UploadResult;
import fr.habitafrance.fichier.model.UploadSlot;
import fr.habitafrance.fichier.model.UploadTicket;
import fr.habitafrance.fichier.repository.FileStore;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.ratelimit.Throttle;
import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.util.HexFormat;
import java.util.Map;
import java.util.Optional;

/**
 * Upload em duas etapas. (1) {@link #requestUpload}: o SERVIDOR escolhe o nome final, confere tipo,
 * tamanho e permissão e assina um PUT para uma chave de STAGING (bucket privado {@code incoming}).
 * (2) {@link #commit}: relê o que chegou, valida tamanho/tipo/assinatura binária e só então COPIA
 * para o nome final — que nunca é sobrescrito. O que não passa é apagado e nunca vira endereçável.
 */
public class DefaultUploadService implements UploadService {
  private static final String STAGING_CACHE = "no-store";
  private final FileAuthorizer authorizer;
  private final FileStore store;
  private final TicketCodec codec;
  private final StorageAccess access;
  private final Clock clock;
  private final StorageProperties props;
  private final SecureRandom random = new SecureRandom();

  public DefaultUploadService(
      FileAuthorizer authorizer,
      FileStore store,
      TicketCodec codec,
      Throttle throttle,
      Clock clock,
      StorageProperties props) {
    this.authorizer = authorizer;
    this.store = store;
    this.codec = codec;
    this.access = new StorageAccess(throttle, props);
    this.clock = clock;
    this.props = props;
  }

  @Override
  public UploadSlot requestUpload(UserId caller, UploadRequest request) {
    access.throttle(caller);
    UploadDestination destination = destination(request.folder());
    FileType type = typeFor(destination, request.contentType());
    checkSize(destination, request.size());
    StorageObject target = destination.newObject(caller.value(), randomHex(), type);
    authorizer.requireWrite(caller, target);

    String incomingKey = caller + "/" + randomHex();
    Duration ttl = Duration.ofSeconds(props.uploadUrlSeconds());
    var presigned =
        store.presignUpload(
            BucketName.INCOMING, incomingKey, type, request.size(), STAGING_CACHE, ttl);
    String ticket =
        codec.encode(
            new UploadTicket(
                caller.value(),
                target,
                incomingKey,
                type,
                request.size(),
                clock.instant().plusSeconds(props.ticketSeconds())));
    return new UploadSlot(
        presigned.url(),
        presigned.headers(),
        ticket,
        target.bucket(),
        target.path().value(),
        props.uploadUrlSeconds());
  }

  @Override
  public UploadResult commit(UserId caller, String token) {
    access.throttle(caller);
    UploadTicket ticket =
        codec.decode(token).orElseThrow(() -> new ApiException(ErrorCode.INVALID_UPLOAD));
    if (!ticket.owner().equals(caller.value())) {
      throw new ApiException(ErrorCode.FORBIDDEN, PolicyFileAuthorizer.DENIED_MESSAGE);
    }
    StorageObject target = ticket.target();
    authorizer.requireWrite(caller, target);
    UploadResult result = new UploadResult(target.bucket(), target.path().value());

    // já publicado (commit repetido ou replay do PUT): nunca sobrescreve, só descarta o staging
    if (store.head(target.bucket(), result.path()).isPresent()) {
      store.delete(BucketName.INCOMING, ticket.incomingKey());
      return result;
    }
    Optional<StoredMeta> meta = store.head(BucketName.INCOMING, ticket.incomingKey());
    if (meta.isEmpty()) {
      throw new ApiException(ErrorCode.UPLOAD_NOT_FOUND);
    }
    if (!acceptable(ticket, meta.get())) {
      store.delete(BucketName.INCOMING, ticket.incomingKey());
      throw new ApiException(ErrorCode.INVALID_UPLOAD);
    }
    store.copy(
        BucketName.INCOMING,
        ticket.incomingKey(),
        target.bucket(),
        result.path(),
        ticket.type().contentType(),
        target.cacheControl());
    store.delete(BucketName.INCOMING, ticket.incomingKey());
    return result;
  }

  private boolean acceptable(UploadTicket ticket, StoredMeta meta) {
    if (meta.size() != ticket.size()
        || meta.size() > ticket.target().area().maxBytes()
        || !ticket.type().contentType().equalsIgnoreCase(meta.contentType())) {
      return false;
    }
    byte[] head = store.readHead(BucketName.INCOMING, ticket.incomingKey(), FileType.HEAD_BYTES);
    return ticket.type().matches(head);
  }

  private static UploadDestination destination(String folder) {
    try {
      return UploadDestination.parse(folder);
    } catch (InvalidObjectPathException e) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "Dossier de destination invalide.");
    }
  }

  private static FileType typeFor(UploadDestination destination, String contentType) {
    return FileType.ofContentType(contentType)
        .filter(destination.area()::allows)
        .orElseThrow(() -> new ApiException(ErrorCode.FILE_TYPE_NOT_ALLOWED));
  }

  private static void checkSize(UploadDestination destination, long size) {
    if (size <= 0) {
      throw new ApiException(ErrorCode.VALIDATION_FAILED);
    }
    if (size > destination.area().maxBytes()) {
      throw new ApiException(
          ErrorCode.FILE_TOO_LARGE, Map.of("max_bytes", destination.area().maxBytes()));
    }
  }

  private String randomHex() {
    byte[] b = new byte[16];
    random.nextBytes(b);
    return HexFormat.of().formatHex(b);
  }
}
