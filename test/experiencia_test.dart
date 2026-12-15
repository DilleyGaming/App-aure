import 'package:flutter_application_1/experiencia.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('la experiencia simplificada es reversible y persistente', () async {
    FlutterSecureStorage.setMockInitialValues({});
    await ExperienciaStore.i.cargar();
    expect(ExperienciaStore.i.simplificada, isTrue);

    await ExperienciaStore.i.cambiar(false);
    expect(ExperienciaStore.i.simplificada, isFalse);

    await ExperienciaStore.i.cargar();
    expect(ExperienciaStore.i.simplificada, isFalse);

    await ExperienciaStore.i.cambiar(true);
    expect(ExperienciaStore.i.simplificada, isTrue);
  });
}
