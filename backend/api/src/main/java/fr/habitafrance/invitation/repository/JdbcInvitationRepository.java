package fr.habitafrance.invitation.repository;

import fr.habitafrance.auth.model.UserId;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcInvitationRepository implements InvitationRepository {
  private final JdbcClient jdbc;

  public JdbcInvitationRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public void setInviter(UserId invitee, UserId inviter) {
    jdbc.sql("select app_fn.invitation_set_inviter(:u, :i)")
        .param("u", invitee.value())
        .param("i", inviter.value())
        .query()
        .listOfRows();
  }

  @Override
  public void markSent(UserId invitee) {
    jdbc.sql("select app_fn.invitation_mark_sent(:u)")
        .param("u", invitee.value())
        .query()
        .listOfRows();
  }
}
