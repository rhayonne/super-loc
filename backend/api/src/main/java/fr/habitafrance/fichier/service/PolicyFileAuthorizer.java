package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.repository.FileAccessRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.util.List;
import java.util.Optional;
import java.util.function.Predicate;

/** Escolhe a política da área do objeto; área sem política = negado (falha fechada). */
public final class PolicyFileAuthorizer implements FileAuthorizer {
  /**
   * Mensagem ÚNICA de recusa: « não existe », « não é seu » e « sem vínculo » não se distinguem.
   */
  public static final String DENIED_MESSAGE = "Accès refusé à ce fichier.";

  private final List<AreaPolicy> policies;

  PolicyFileAuthorizer(List<AreaPolicy> policies) {
    this.policies = List.copyOf(policies);
  }

  static List<AreaPolicy> defaultPolicies(FileAccessRepository access) {
    return List.of(
        new PublicPhotoPolicy(),
        new EdlFilePolicy(access),
        new SignaturePolicy(),
        new CoffrePolicy(access));
  }

  public static PolicyFileAuthorizer standard(FileAccessRepository access) {
    return new PolicyFileAuthorizer(defaultPolicies(access));
  }

  @Override
  public void requireWrite(UserId caller, StorageObject object) {
    require(object, p -> p.canWrite(caller, object));
  }

  @Override
  public void requireRead(UserId caller, StorageObject object) {
    require(object, p -> p.canRead(caller, object));
  }

  @Override
  public void requireDelete(UserId caller, StorageObject object) {
    require(object, p -> p.canDelete(caller, object));
  }

  private void require(StorageObject object, Predicate<AreaPolicy> rule) {
    Optional<AreaPolicy> policy =
        policies.stream().filter(p -> p.area() == object.area()).findFirst();
    if (policy.isEmpty() || !rule.test(policy.get())) {
      throw new ApiException(ErrorCode.FORBIDDEN, DENIED_MESSAGE);
    }
  }
}
