package fr.habitafrance.compte.repository;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.Profil;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

/** Perfis de negócio ({@code Users_Client}) lidos SÓ pelas funções {@code app_fn.*}. */
public interface ProfilRepository {
  Optional<Profil> find(UserId id);

  List<Profil> findAll(Collection<UserId> ids);

  Optional<Profil> findByEmail(String email);
}
