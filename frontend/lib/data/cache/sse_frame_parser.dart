import 'dart:async';
import 'dart:convert';

/// Un quadro (« frame ») Server-Sent Events, tel que décrit par la spec WHATWG
/// (`text/event-stream`) et par le contrat du backend
/// (`docs/infra/BACKEND_SPRING.md` § 13.2).
class SseFrame {
  /// Valeur de `event:` (défaut de la spec : `message`).
  final String event;

  /// Lignes `data:` jointes par `\n`.
  final String data;

  /// Valeur de `id:` **de ce quadro** (`null` = pas d'`id:` ; les quadros
  /// `resync` du serveur n'en ont pas, voir le contrat).
  final String? id;

  /// Valeur de `retry:` (ms), si valide.
  final int? retry;

  const SseFrame({
    required this.event,
    required this.data,
    this.id,
    this.retry,
  });

  @override
  String toString() => 'SseFrame($event, id: $id, ${data.length} car.)';
}

/// Décode un flux d'octets SSE en quadros. **Pur** : ni réseau ni Flutter,
/// testable avec n'importe quel découpage des octets.
///
/// Règles (spec) : fins de ligne `\n`, `\r\n` ou `\r` ; une ligne vide
/// termine le quadro ; une ligne commençant par `:` est un commentaire
/// (heartbeat `: hb`) ; `champ: valeur` retire **un seul** espace de tête ;
/// plusieurs `data:` sont joints par `\n` ; un quadro sans `data:` n'est pas
/// livré ; un quadro inachevé en fin de flux est jeté ; le BOM initial est
/// ignoré ; un caractère UTF-8 coupé entre deux morceaux est reconstitué.
/// Une erreur du flux d'octets est propagée telle quelle.
Stream<SseFrame> parseSse(Stream<List<int>> bytes) {
  // Pas de `async*` : annuler un générateur suspendu sur un `await` ne
  // propagerait l'annulation à la source qu'au prochain `yield` — c'est-à-dire
  // jamais sur un flux silencieux. Ici l'annulation est immédiate.
  late StreamController<SseFrame> out;
  StreamSubscription<String>? sub;
  final assembler = _FrameAssembler();
  var first = true;
  var skipLf = false; // « \r » en fin de morceau : le « \n » suivant en fait partie
  final line = StringBuffer();

  void onText(String text) {
    var s = text;
    if (first) {
      first = false;
      if (s.startsWith('\uFEFF')) s = s.substring(1);
    }
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '\n' && skipLf) {
        skipLf = false;
        continue;
      }
      skipLf = false;
      if (ch == '\r' || ch == '\n') {
        skipLf = ch == '\r';
        final frame = assembler.addLine(line.toString());
        line.clear();
        if (frame != null) out.add(frame);
      } else {
        line.write(ch);
      }
    }
  }

  out = StreamController<SseFrame>(
    onListen: () {
      sub = bytes
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(
            onText,
            onError: out.addError,
            // Fin de flux : la ligne et le quadro en cours sont jetés (spec).
            onDone: out.close,
          );
    },
    onPause: () => sub?.pause(),
    onResume: () => sub?.resume(),
    onCancel: () => sub?.cancel(),
  );
  return out.stream;
}

class _FrameAssembler {
  String _event = '';
  final StringBuffer _data = StringBuffer();
  bool _hasData = false;
  String? _id;
  int? _retry;

  SseFrame? addLine(String line) {
    if (line.isEmpty) return _dispatch();
    if (line.startsWith(':')) return null; // commentaire / heartbeat
    final colon = line.indexOf(':');
    final String field;
    String value;
    if (colon < 0) {
      field = line;
      value = '';
    } else {
      field = line.substring(0, colon);
      value = line.substring(colon + 1);
      if (value.startsWith(' ')) value = value.substring(1);
    }
    switch (field) {
      case 'event':
        _event = value;
      case 'data':
        if (_hasData) _data.write('\n');
        _data.write(value);
        _hasData = true;
      case 'id':
        if (!value.contains('\u0000')) _id = value;
      case 'retry':
        if (RegExp(r'^\d+$').hasMatch(value)) _retry = int.tryParse(value);
    }
    return null;
  }

  SseFrame? _dispatch() {
    final frame = _hasData
        ? SseFrame(
            event: _event.isEmpty ? 'message' : _event,
            data: _data.toString(),
            id: _id,
            retry: _retry,
          )
        : null;
    _event = '';
    _data.clear();
    _hasData = false;
    _id = null;
    _retry = null;
    return frame;
  }
}
