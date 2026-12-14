import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/permisos.dart';

void main() {
  group('URL de conexión externa', () {
    test('acepta HTTPS y expone el dominio visible', () {
      final conexion = Conexion(
        id: '1',
        servicio: 'Ejemplo',
        url: 'https://accounts.example.com/oauth/authorize?client=aure',
      );
      expect(conexion.uriSegura, isNotNull);
      expect(conexion.dominio, 'accounts.example.com');
    });

    test('rechaza HTTP, credenciales embebidas y direcciones inválidas', () {
      Conexion crear(String url) => Conexion(id: '1', servicio: 'Ejemplo', url: url);
      expect(crear('http://accounts.example.com').uriSegura, isNull);
      expect(crear('https://usuario:clave@example.com').uriSegura, isNull);
      expect(crear('esto no es una url').uriSegura, isNull);
    });
  });
}
