import 'package:flutter_application_1/fondo_avisos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('direcciones del vigia', () {
    test('solo entrega endpoints aprobados por PoliticaConexion', () {
      expect(
        direccionesVigiaSeguras(
          'http://homeassistant.local:8123/',
          'https://casa.example.com:8443///',
        ),
        ['http://homeassistant.local:8123', 'https://casa.example.com:8443'],
      );
      expect(
        direccionesVigiaSeguras(
          'http://homeassistant.local:8123',
          'http://100.77.223.66:8123',
        ),
        ['http://homeassistant.local:8123', 'http://100.77.223.66:8123'],
      );
    });

    test('pone en cuarentena el endpoint exterior HTTP no Tailscale', () {
      expect(
        direccionesVigiaSeguras(
          'http://192.168.1.20:8123',
          'http://casa.example.com:8123',
        ),
        ['http://192.168.1.20:8123'],
      );
    });

    test('no entrega endpoints locales inseguros ni URLs con credenciales', () {
      expect(direccionesVigiaSeguras('http://casa.example.com:8123', null), isNull);
      expect(
        direccionesVigiaSeguras('https://usuario:clave@casa.example.com', null),
        isNull,
      );
      expect(
        direccionesVigiaSeguras(
          'http://192.168.1.20:8123',
          'https://usuario:clave@casa.example.com:8443',
        ),
        ['http://192.168.1.20:8123'],
      );
      expect(direccionesVigiaSeguras(null, 'https://casa.example.com'), isNull);
    });
  });
}