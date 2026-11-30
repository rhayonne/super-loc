package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.UserResponse;
import fr.habitafrance.auth.dto.UserUpdateRequest;
import fr.habitafrance.auth.model.ProfileUpdate;
import fr.habitafrance.auth.service.CurrentUserService;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.LinkedHashMap;
import java.util.Map;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/auth/v1/user")
class UserController {
  private final CurrentUserService service;

  UserController(CurrentUserService service) {
    this.service = service;
  }

  @GetMapping
  UserResponse get(@AuthenticationPrincipal AuthenticatedPrincipal who) {
    return AuthMapper.user(service.currentOrSetup(who));
  }

  @PutMapping
  UserResponse put(
      @AuthenticationPrincipal AuthenticatedPrincipal who, @RequestBody UserUpdateRequest body) {
    Map<String, String> data = new LinkedHashMap<>();
    if (body.data() != null) {
      body.data()
          .forEach(
              (k, v) -> {
                if (v instanceof String s) {
                  data.put(k, s);
                }
              });
    }
    return AuthMapper.user(
        service.update(
            who, new ProfileUpdate(data, body.password() != null, body.email() != null)));
  }
}
