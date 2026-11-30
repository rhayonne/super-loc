package fr.habitafrance.fichier.controller;

import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.fichier.dto.CommitRequest;
import fr.habitafrance.fichier.dto.CommitResponse;
import fr.habitafrance.fichier.dto.RemoveRequest;
import fr.habitafrance.fichier.dto.RemovedFile;
import fr.habitafrance.fichier.dto.SignRequest;
import fr.habitafrance.fichier.dto.SignResponse;
import fr.habitafrance.fichier.dto.UploadUrlRequest;
import fr.habitafrance.fichier.dto.UploadUrlResponse;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileDownload;
import fr.habitafrance.fichier.model.SignedRead;
import fr.habitafrance.fichier.model.UploadRequest;
import fr.habitafrance.fichier.model.UploadResult;
import fr.habitafrance.fichier.model.UploadSlot;
import fr.habitafrance.fichier.service.DownloadService;
import fr.habitafrance.fichier.service.RemovalService;
import fr.habitafrance.fichier.service.UploadService;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.List;
import org.springframework.core.io.InputStreamResource;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * HTTP dos arquivos: só converte entrada/saída e escolhe o status. As regras (quem pode o quê,
 * tipos, tamanhos, nomes) estão em {@code fichier.service}. Toda rota exige o NOSSO JWT + sessão
 * válida.
 */
@RestController
@RequestMapping("/storage/v1/object")
class StorageController {
  private static final String PUBLIC_PHOTOS = "/storage/v1/object/public/photos/";
  private final UploadService uploads;
  private final DownloadService downloads;
  private final RemovalService removals;
  private final CallerResolver callers;

  StorageController(
      UploadService uploads,
      DownloadService downloads,
      RemovalService removals,
      CallerResolver callers) {
    this.uploads = uploads;
    this.downloads = downloads;
    this.removals = removals;
    this.callers = callers;
  }

  @PostMapping("/upload-url")
  UploadUrlResponse uploadUrl(
      @AuthenticationPrincipal AuthenticatedPrincipal who, @RequestBody UploadUrlRequest body) {
    UploadSlot slot =
        uploads.requestUpload(
            callers.resolve(who).id(),
            new UploadRequest(body.folder(), body.contentType(), body.size()));
    return new UploadUrlResponse(
        slot.url(),
        slot.headers(),
        slot.ticket(),
        slot.bucket().id(),
        slot.path(),
        slot.expiresInSeconds());
  }

  @PostMapping("/commit")
  CommitResponse commit(
      @AuthenticationPrincipal AuthenticatedPrincipal who, @RequestBody CommitRequest body) {
    UploadResult r = uploads.commit(callers.resolve(who).id(), body.ticket());
    String publicPath = r.bucket() == BucketName.PHOTOS ? PUBLIC_PHOTOS + r.path() : null;
    return new CommitResponse(r.bucket().id(), r.path(), publicPath);
  }

  @PostMapping("/sign/{bucket}/{*path}")
  SignResponse sign(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @PathVariable String bucket,
      @PathVariable String path,
      @RequestBody(required = false) SignRequest body) {
    int wanted = body == null || body.expiresIn() == null ? 0 : body.expiresIn();
    SignedRead r =
        downloads.sign(callers.resolve(who).id(), bucketOf(bucket), withoutSlash(path), wanted);
    return new SignResponse(r.url(), r.expiresInSeconds());
  }

  @GetMapping("/{bucket}/{*path}")
  ResponseEntity<InputStreamResource> download(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @PathVariable String bucket,
      @PathVariable String path) {
    FileDownload d =
        downloads.open(callers.resolve(who).id(), bucketOf(bucket), withoutSlash(path));
    return ResponseEntity.ok()
        .contentType(MediaType.parseMediaType(d.file().contentType()))
        .contentLength(d.file().size())
        .header(HttpHeaders.CACHE_CONTROL, d.cacheControl())
        .body(new InputStreamResource(d.file().content()));
  }

  @DeleteMapping("/{bucket}")
  List<RemovedFile> remove(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @PathVariable String bucket,
      @RequestBody RemoveRequest body) {
    return removals.remove(callers.resolve(who).id(), bucketOf(bucket), body.prefixes()).stream()
        .map(RemovedFile::new)
        .toList();
  }

  private static BucketName bucketOf(String id) {
    return BucketName.fromApiId(id).orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND));
  }

  private static String withoutSlash(String path) {
    return path.startsWith("/") ? path.substring(1) : path;
  }
}
