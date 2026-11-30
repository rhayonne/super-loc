package fr.habitafrance.temps_reel.model;

/**
 * O que o CLIENTE vê de uma mudança: tabela, operação e id da linha. Nunca a audiência (ela contém
 * o id da outra parte da conversa) e nunca conteúdo — o app relê pelo PostgREST, sob RLS.
 */
public record ClientEvent(Entite entite, Operation operation, long rowId) {
  /** JSON do campo {@code data} do SSE. Só valores fixos/numéricos: nada a escapar. */
  public String json() {
    return "{\"table\":\""
        + entite.table()
        + "\",\"op\":\""
        + operation.name()
        + "\",\"id\":"
        + rowId
        + "}";
  }
}
