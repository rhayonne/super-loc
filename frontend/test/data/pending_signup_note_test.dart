import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/pending_signup_note.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('guarda a nota e a devolve UMA vez (e-mail normalizado)', () async {
    await PendingSignupNote.save('  Jean@Exemple.FR ', 'Je gère 3 biens');
    expect(await PendingSignupNote.take('jean@exemple.fr'), 'Je gère 3 biens');
    expect(await PendingSignupNote.take('jean@exemple.fr'), isNull);
  });

  test('nota vazia ou só espaços: nada é guardado', () async {
    await PendingSignupNote.save('a@b.fr', '   ');
    expect(await PendingSignupNote.take('a@b.fr'), isNull);
    await PendingSignupNote.save('a@b.fr', null);
    expect(await PendingSignupNote.take('a@b.fr'), isNull);
  });

  test('outro e-mail não lê a nota', () async {
    await PendingSignupNote.save('a@b.fr', 'x');
    expect(await PendingSignupNote.take('c@d.fr'), isNull);
    expect(await PendingSignupNote.take('a@b.fr'), 'x');
  });

  test('limita o tamanho (2000, como a edge function)', () async {
    await PendingSignupNote.save('a@b.fr', 'x' * 5000);
    expect((await PendingSignupNote.take('a@b.fr'))!.length, 2000);
  });
}
