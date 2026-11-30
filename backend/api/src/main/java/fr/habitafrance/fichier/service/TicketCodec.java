package fr.habitafrance.fichier.service;

import fr.habitafrance.fichier.model.UploadTicket;
import java.util.Optional;

/** Assina e verifica o recibo de upload (sem estado no servidor). */
public interface TicketCodec {
  String encode(UploadTicket ticket);

  /** Vazio para qualquer recibo adulterado, expirado ou malformado. */
  Optional<UploadTicket> decode(String token);
}
