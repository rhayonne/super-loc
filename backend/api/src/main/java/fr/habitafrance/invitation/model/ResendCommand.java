package fr.habitafrance.invitation.model;

import fr.habitafrance.auth.model.UserId;
import java.util.Optional;

public record ResendCommand(
    UserId target,
    UserId invitedBy,
    String invitedByName,
    Optional<String> mailTo,
    Optional<String> redirectTo) {}
