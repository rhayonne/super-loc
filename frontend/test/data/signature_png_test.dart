import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/pg_storage_api.dart';
import 'package:habitafrance/data/datasources/signatures.dart';
import 'package:image/image.dart' as img;

/// Sur le nouveau backend une signature est un **PNG ≤ 2 Mo** (vérifié sur les
/// octets). Une image choisie dans la galerie est souvent un JPEG de plusieurs
/// Mo : on la normalise avant l'envoi, sinon la signature serait refusée.
void main() {
  Uint8List jpeg({int w = 800, int h = 600}) {
    final im = img.noise(img.Image(width: w, height: h), 60);
    return Uint8List.fromList(img.encodeJpg(im, quality: 90));
  }

  test('un PNG reste inchangé (mêmes octets, transparence préservée)', () {
    final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 20, height: 10, numChannels: 4)));
    final out = SignaturesDatasource.normalizeSignatureImage(png);
    expect(out, same(png));
    expect(PgStorageRules.sniffMime(out), 'image/png');
  });

  test('un JPEG de la galerie devient un vrai PNG décodable', () {
    final out = SignaturesDatasource.normalizeSignatureImage(jpeg(w: 200, h: 100));
    expect(PgStorageRules.sniffMime(out), 'image/png');
    final back = img.decodePng(out)!;
    expect(back.width, 200);
    expect(back.height, 100);
  });

  test('une grande photo est réduite pour tenir sous 2 Mo', () {
    final big = jpeg(w: 3000, h: 2000);
    final out = SignaturesDatasource.normalizeSignatureImage(big);
    expect(PgStorageRules.sniffMime(out), 'image/png');
    expect(out.length, lessThanOrEqualTo(PgStorageRules.signatureMaxBytes));
  });

  test('octets illisibles : rendus tels quels (le refus dira le format)', () {
    final junk = Uint8List.fromList([1, 2, 3, 4, 5]);
    expect(SignaturesDatasource.normalizeSignatureImage(junk), junk);
  });
}
