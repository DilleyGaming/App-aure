import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('una lista vacia no rompe el constructor y no se puede aplicar', () {
    final home = HaHome(const [], 'token');
    addTearDown(home.dispose);

    expect(home.direcciones, isEmpty);
    expect(home.actualizarDirecciones(const []), isFalse);
  });

  test('cambiar a una sola direccion actualiza el endpoint activo', () {
    final home = HaHome(['http://192.168.1.10:8123'], 'token');
    addTearDown(home.dispose);

    expect(home.actualizarDirecciones(['http://192.168.1.20:8123']), isTrue);
    expect(home.baseUrl, 'http://192.168.1.20:8123');
    expect(home.direcciones, ['http://192.168.1.20:8123']);
  });

  test('el motor rechaza un endpoint principal inseguro sin alterar el actual', () {
    final home = HaHome(['http://192.168.1.10:8123'], 'token');
    addTearDown(home.dispose);

    expect(home.actualizarDirecciones(['http://fcevil.example']), isFalse);
    expect(home.baseUrl, 'http://192.168.1.10:8123');
    expect(home.direcciones, ['http://192.168.1.10:8123']);
  });

  test('el motor pone en cuarentena un endpoint exterior inseguro', () {
    final home = HaHome(['http://192.168.1.10:8123'], 'token');
    addTearDown(home.dispose);

    expect(
      home.actualizarDirecciones([
        'http://192.168.1.10:8123',
        'http://casa.example.com',
      ]),
      isTrue,
    );
    expect(home.direcciones, ['http://192.168.1.10:8123']);
  });

  test('la lista publicada es de solo lectura', () {
    final home = HaHome(['http://192.168.1.10:8123'], 'token');
    addTearDown(home.dispose);

    expect(
      () => home.direcciones.add('https://attacker.example'),
      throwsUnsupportedError,
    );
  });
}
