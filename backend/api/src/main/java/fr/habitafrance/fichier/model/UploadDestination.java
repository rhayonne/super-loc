package fr.habitafrance.fichier.model;

import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Para ONDE o cliente quer enviar um arquivo (a « pasta » que o app já usa: {@code chambres},
 * {@code signatures}, {@code coffre}, {@code etat_de_lieux/{id}/{tipo}}). O NOME do objeto nunca
 * vem do cliente: {@code <pasta>/<uid do JWT>/<aleatório>.<ext>}.
 */
public record UploadDestination(StorageArea area, BucketName bucket, String prefix) {
  private static final Pattern PHOTO_FOLDER = Pattern.compile("[a-z][a-z0-9_]{0,31}");
  private static final Pattern EDL_FOLDER =
      Pattern.compile("etat_de_lieux/([0-9]{1,18})/([a-z][a-z0-9_]{0,31})");

  public static UploadDestination parse(String folder) {
    if (folder == null) {
      throw new InvalidObjectPathException();
    }
    if ("coffre".equals(folder)) {
      return new UploadDestination(StorageArea.COFFRE, BucketName.DOCUMENTS, "coffre");
    }
    if ("signatures".equals(folder)) {
      return new UploadDestination(StorageArea.SIGNATURE, BucketName.DOCUMENTS, "signatures");
    }
    Matcher edl = EDL_FOLDER.matcher(folder);
    if (edl.matches()) {
      return new UploadDestination(StorageArea.EDL_FILE, BucketName.DOCUMENTS, folder);
    }
    if (PHOTO_FOLDER.matcher(folder).matches() && !"etat_de_lieux".equals(folder)) {
      return new UploadDestination(StorageArea.PUBLIC_PHOTO, BucketName.PHOTOS, folder);
    }
    throw new InvalidObjectPathException();
  }

  /** O objeto com o nome gerado pelo servidor: o dono é SEMPRE quem está no JWT. */
  public StorageObject newObject(UUID owner, String randomHex, FileType type) {
    return StorageObject.parse(
        bucket, prefix + "/" + owner + "/" + randomHex + "." + type.extension());
  }
}
