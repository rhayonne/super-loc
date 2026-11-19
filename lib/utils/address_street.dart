/// Retire d'un libellé BAN (« 24 Rue Saint-Pierre 14000 Caen ») le **code
/// postal et la ville** de queue, pour ne garder que « 24 Rue Saint-Pierre ».
///
/// Pourquoi : « Mon adresse » a trois champs (adresse, code postal, ville) et
/// le bail les recolle (`joinAddress`). Si le champ « Adresse » garde le
/// libellé complet de la BAN, code postal et ville apparaissaient **deux fois**
/// à l'écran. On ne grave donc que la voie (numéro compris) dans « Adresse ».
///
/// Prudent : on ne coupe que si la queue est bien « [postcode] [ville] » (code
/// postal identique à [postcode] quand il est connu, ville identique — sans
/// accent ni casse — à [city] quand elle est connue). Sinon, [label] est rendu
/// tel quel : mieux vaut une répétition qu'une adresse amputée à tort.
String streetOnly(String label, {String? postcode, String? city}) {
  final text = label.trim();
  final m = _tailRe.firstMatch(text);
  if (m == null) return text;
  final cp = m.group(1)!;
  final rest = m.group(2)!.trim();
  final wantCp = postcode?.trim() ?? '';
  final wantCity = city?.trim() ?? '';
  if (wantCp.isNotEmpty && cp != wantCp) return text;
  if (wantCity.isNotEmpty) {
    final a = _fold(rest);
    final b = _fold(wantCity);
    if (a != b && !a.startsWith('$b ')) return text;
  }
  final street = text
      .substring(0, m.start)
      .replaceAll(RegExp(r'[\s,]+$'), '')
      .trim();
  // Une « adresse » réduite à rien (label = seulement CP + ville) : on garde tout.
  return street.isEmpty ? text : street;
}

final _tailRe = RegExp(r'[\s,]+(\d{5})[\s,]+(\S.*)$');

String _fold(String s) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final ch = String.fromCharCode(r);
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().replaceAll(RegExp(r"[\s'’\-]+"), ' ').trim();
}
