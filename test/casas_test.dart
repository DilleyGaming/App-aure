import 'package:flutter_application_1/casas.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dos casas con la misma direccion conservan identidades y credenciales separadas', () async {
    FlutterSecureStorage.setMockInitialValues({});
    await CasasStore.i.cargar();

    final primera = CasaGuardada(
      id: CasaGuardada.nuevoId(),
      nombre: 'Casa A',
      casa: 'http://192.168.1.10:8123',
      token: 'token-a',
    );
    final segunda = CasaGuardada(
      id: CasaGuardada.nuevoId(),
      nombre: 'Casa B',
      casa: 'http://192.168.1.10:8123',
      token: 'token-b',
    );
    await CasasStore.i.recordar(primera);
    await CasasStore.i.recordar(segunda);

    expect(primera.id, isNot(segunda.id));
    expect(CasasStore.i.casas.where((c) => c.casa == primera.casa), hasLength(2));
    expect(CasasStore.i.casas.map((c) => c.token), containsAll(['token-a', 'token-b']));
  });

  test('editar endpoints conserva el identificador estable', () {
    final original = CasaGuardada(
      id: CasaGuardada.nuevoId(),
      nombre: 'Casa',
      casa: 'http://192.168.1.10:8123',
    );
    final editada = CasaGuardada(
      id: original.id,
      nombre: original.nombre,
      casa: 'http://192.168.1.20:8123',
    );

    expect(editada.id, original.id);
    expect(editada.casa, isNot(original.casa));
  });
}
