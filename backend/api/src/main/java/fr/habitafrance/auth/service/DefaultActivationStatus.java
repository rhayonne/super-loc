package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.UserRepository;
import java.util.Collection;
import java.util.Set;
import java.util.stream.Collectors;
import org.springframework.stereotype.Service;

@Service
public class DefaultActivationStatus implements ActivationStatus {
  private final UserRepository users;

  public DefaultActivationStatus(UserRepository users) {
    this.users = users;
  }

  @Override
  public Set<UserId> pending(Collection<UserId> ids) {
    return ids.stream()
        .filter(
            id -> users.findById(id).filter(u -> u.needsCompletion() && !u.isDeleted()).isPresent())
        .collect(Collectors.toSet());
  }
}
