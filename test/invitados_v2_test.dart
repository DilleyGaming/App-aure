import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/invitados.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const code = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn';

  group('QR de invitado v2 estricto', () {
    test('acepta únicamente el contrato exacto', () {
      final qr = Invitados.leerQr(
        'aure://guest/redeem?v=2&issuer=https%3A%2F%2Fgateway.example&code=$code',
      );
      expect(qr, isNotNull);
      expect(qr!.issuer.toString(), 'https://gateway.example');
      expect(qr.code, code);
    });

    test('rechaza issuer y parámetros inseguros', () {
      final invalidos = [
        'aure://guest/redeem?v=2&issuer=http%3A%2F%2Fgateway.example&code=$code',
        'aure://guest/redeem?v=2&issuer=https%3A%2F%2Fu%3Ap%40gateway.example&code=$code',
        'aure://guest/redeem?v=2&issuer=https%3A%2F%2Fgateway.example%3A8123&code=$code',
        'aure://guest/redeem?v=2&issuer=https%3A%2F%2Fgateway.example%2Fbase&code=$code',
        'aure://guest/redeem?v=2&issuer=https%3A%2F%2Fgateway.example&code=$code&extra=1',
        'aure://guest/redeem?v=2&issuer=https%3A%2F%2Fgateway.example&code=corto',
      ];
      for (final value in invalidos) {
        expect(Invitados.leerQr(value), isNull, reason: value);
      }
    });

    test('rechaza QR heredado con credenciales', () {
      const legacy = 'aure://invitado?casa=http%3A%2F%2Fha.local&u=guest&p=secret';
      expect(Invitados.leerQr(legacy), isNull);
      expect(Invitados.esQrLegacy(legacy), isTrue);
    });
  });

  test('canje no sigue redirecciones', () async {
    var followRedirects = true;
    final client = MockClient((request) async {
      followRedirects = request.followRedirects;
      return http.Response('', 302, headers: {'location': 'https://evil.example'});
    });
    final result = await Invitados.canjear(
      InvitacionQr(issuer: Uri.parse('https://gateway.example'), code: code),
      client: client,
    );
    expect(followRedirects, isFalse);
    expect(result.sesion, isNull);
  });

  test('almacenamiento conserva sesión pero nunca código', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final session = SesionInvitado(
      issuer: Uri.parse('https://gateway.example'),
      token: 'bearer-token',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      areas: const ['salon'],
      scopes: const ['light'],
    );
    await Invitados.guardarSesion(session);
    final stored = await const FlutterSecureStorage().readAll();
    expect(stored.values, isNot(contains(code)));
    expect(stored.keys.where((key) => key.contains('code') || key.contains('codigo')), isEmpty);
    final restored = await Invitados.sesion();
    expect(restored!.token, 'bearer-token');
    expect(restored.areas, ['salon']);
    expect(restored.scopes, ['light']);
  });

  test('interpreta respuesta de canje', () async {
    final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    final client = MockClient((request) async => http.Response(
          jsonEncode({
            'token': 'token',
            'session': {
              'expires_at': expires,
              'areas': ['salon'],
              'scopes': ['light'],
            },
          }),
          201,
        ));
    final result = await Invitados.canjear(
      InvitacionQr(issuer: Uri.parse('https://gateway.example'), code: code),
      client: client,
    );
    expect(result.sesion?.token, 'token');
    expect(result.sesion?.caducada, isFalse);
  });
}
