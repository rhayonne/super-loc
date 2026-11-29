package fr.habitafrance.auth.dto;

import java.util.Map;

/**
 * PUT /user: só {@code data} é aceito; {@code password}/{@code email} presentes são recusados pelo
 * serviço.
 */
public record UserUpdateRequest(Map<String, Object> data, String password, String email) {}
