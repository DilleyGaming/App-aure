import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/seguridad/politica_conexion.dart';

void main() {
  group('PoliticaConexion', () {
    test('acepta HTTPS dentro y fuera de casa', () {
      expect(PoliticaConexion.validar('https://casa.example.com'), isNull);
      expect(PoliticaConexion.validar('https://casa.example.com', exterior: true), isNull);
    });

    test('acepta HTTP solo en redes locales', () {
      for (final url in [
        'http://127.0.0.1:8123',
        'http://192.168.1.15:8123',
        'http://10.0.0.2',
        'http://172.31.4.2',
        'http://homeassistant.local:8123',
        'http://[fc00::1]:8123',
        'http://[fe80::1]:8123',
      ]) {
        expect(PoliticaConexion.validar(url), isNull, reason: url);
      }
    });

    test('rechaza HTTP externo y cualquier direccion exterior HTTP', () {
      expect(PoliticaConexion.validar('http://casa.example.com'), 'insecure');
      expect(PoliticaConexion.validar('http://fcevil.example'), 'insecure');
      expect(PoliticaConexion.validar('http://fdattacker.example'), 'insecure');
      expect(PoliticaConexion.validar('http://192.168.1.15', exterior: true), 'insecure');
    });

    test('pone en cuarentena una direccion exterior guardada insegura', () {
      expect(
        PoliticaConexion.direccionesSeguras('http://homeassistant.local:8123', 'http://casa.example.com'),
        ['http://homeassistant.local:8123'],
      );
      expect(
        PoliticaConexion.direccionesSeguras('http://casa.example.com', 'https://casa.example.com'),
        isNull,
      );
    });

    test('rechaza credenciales y esquemas inesperados', () {
      expect(PoliticaConexion.validar('https://user:pass@casa.example.com'), 'credentials');
      expect(PoliticaConexion.validar('ftp://casa.example.com'), 'scheme');
      expect(PoliticaConexion.validar('casa.example.com'), 'invalid');
    });
  });
}
