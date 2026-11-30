package fr.habitafrance.compte.dto;

import com.fasterxml.jackson.annotation.JsonProperty;

/** As chaves são camelCase (contrato das edge functions; o Jackson global é snake_case). */
public record ManageUserAuthRequest(
    @JsonProperty("targetUserId") String targetUserId,
    @JsonProperty("action") String action,
    @JsonProperty("newPassword") String newPassword) {

  @Override
  public String toString() {
    return "ManageUserAuthRequest[***]";
  }
}
