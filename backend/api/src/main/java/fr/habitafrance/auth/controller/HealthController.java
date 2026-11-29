package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.HealthResponse;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/** Sonda: sem dados, sem banco (liveness). */
@RestController
@RequestMapping("/auth/v1")
class HealthController {
  @GetMapping("/health")
  HealthResponse health() {
    return new HealthResponse("ok");
  }
}
