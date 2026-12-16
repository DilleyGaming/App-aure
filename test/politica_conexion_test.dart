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
        'http://100.77.223.66:8123',
      ]) {
        expect(PoliticaConexion.validar(url), isNull, reason: url);
      }
    });

    test('acepta HTTP exterior solo dentro del rango usado por Tailscale', () {
      expect(
        PoliticaConexion.validar('http://100.63.255.255:8123', exterior: true),
        PoliticaConexion.errorHttpExteriorNoTailscale,
      );
      expect(
        PoliticaConexion.validar('http://100.64.0.0:8123', exterior: true),
        isNull,
      );
      expect(
        PoliticaConexion.validar('http://100.77.223.66:8123', exterior: true),
        isNull,
      );
      expect(
        PoliticaConexion.validar('http://100.127.255.254:8123', exterior: true),
        isNull,
      );
      expect(
        PoliticaConexion.validar('http://100.127.255.255:8123', exterior: true),
        isNull,
      );
      expect(
        PoliticaConexion.validar('http://100.128.0.1:8123', exterior: true),
        PoliticaConexion.errorHttpExteriorNoTailscale,
      );
    });

    test('rechaza HTTP externo y cualquier direccion exterior HTTP', () {
      expect(PoliticaConexion.validar('http://casa.example.com'), 'insecure');
      expect(PoliticaConexion.validar('http://fcevil.example'), 'insecure');
      expect(PoliticaConexion.validar('http://fdattacker.example'), 'insecure');
      expect(
        PoliticaConexion.validar('http://192.168.1.15', exterior: true),
        PoliticaConexion.errorHttpExteriorNoTailscale,
      );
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
      expect(
        PoliticaConexion.validar('http://user:pass@100.77.223.66:8123', exterior: true),
        'credentials',
      );
      expect(PoliticaConexion.validar('ftp://casa.example.com'), 'scheme');
      expect(PoliticaConexion.validar('casa.example.com'), 'invalid');
    });

    test('respeta puertos explicitos sin ampliar los rangos permitidos', () {
      expect(PoliticaConexion.validar('http://192.168.0.8:80'), isNull);
      expect(PoliticaConexion.validar('https://casa.example.com:8443', exterior: true), isNull);
      expect(PoliticaConexion.validar('http://100.64.0.0:1', exterior: true), isNull);
      expect(PoliticaConexion.validar('http://100.127.255.255:65535', exterior: true), isNull);
      expect(
        PoliticaConexion.validar('http://100.128.0.0:8123', exterior: true),
        PoliticaConexion.errorHttpExteriorNoTailscale,
      );
    });
  });
}
