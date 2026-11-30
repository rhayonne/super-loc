package fr.habitafrance.fichier.model;

/**
 * Caminho/pasta de arquivo malformado ou fora do formato gerado pelo servidor. Mensagem fixa e
 * segura.
 */
public class InvalidObjectPathException extends IllegalArgumentException {
  public InvalidObjectPathException() {
    super("Chemin de fichier invalide.");
  }
}
