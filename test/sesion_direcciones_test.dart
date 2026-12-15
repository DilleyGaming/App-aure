import 'package:flutter_application_1/sesion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizacion de direcciones Home Assistant', () {
    test('completa esquema y puerto estándar en IP local y Tailscale', () {
      expect(Sesion.limpiar('192.168.1.136'), 'http://192.168.1.136:8123');
      expect(Sesion.limpiar('http://192.168.1.136'), 'http://192.168.1.136:8123');
      expect(Sesion.limpiar('100.77.223.66'), 'http://100.77.223.66:8123');
    });

    test('respeta puertos explícitos y HTTPS', () {
      expect(Sesion.limpiar('http://192.168.1.136:80'), 'http://192.168.1.136:80');
      expect(Sesion.limpiar('http://192.168.1.136:8123'), 'http://192.168.1.136:8123');
      expect(Sesion.limpiar('http://[fc00::1]:80'), 'http://[fc00::1]:80');
      expect(Sesion.limpiar('https://casa.example.com'), 'https://casa.example.com');
      expect(Sesion.limpiar('https://100.77.223.66'), 'https://100.77.223.66');
    });

    test('acepta esquemas escritos con mayúsculas', () {
      expect(Sesion.limpiar('HTTP://192.168.1.136'), 'http://192.168.1.136:8123');
      expect(Sesion.limpiar('HTTPS://casa.example.com'), 'https://casa.example.com');
    });
  });
}
