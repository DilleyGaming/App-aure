import 'dart:convert';

import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('transporte guest carga solo entidades gateway y separa acciones múltiples', () async {
    final acciones = <Map<String, dynamic>>[];
    final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer guest-token');
      switch (request.url.path) {
        case '/v1/guest/session':
          return http.Response(
            jsonEncode({'expires_at': expires, 'areas': ['salon'], 'scopes': ['light']}),
            200,
          );
        case '/v1/guest/entities':
          return http.Response(
            jsonEncode({
              'entities': [
                {
                  'entity_id': 'light.uno',
                  'state': 'on',
                  'attributes': {'friendly_name': 'Uno'},
                  'area_id': 'salon',
                  'area_name': 'Salón',
                },
                {
                  'entity_id': 'light.dos',
                  'state': 'off',
                  'attributes': {'friendly_name': 'Dos'},
                  'area_id': 'salon',
                  'area_name': 'Salón',
                },
              ],
            }),
            200,
          );
        case '/v1/guest/actions':
          acciones.add(Map<String, dynamic>.from(jsonDecode(request.body) as Map));
          return http.Response('{"ok":true}', 200);
      }
      fail('Endpoint HA directo o inesperado: ${request.url}');
    });
    final home = HaHome.guest(
      Uri.parse('https://gateway.example'),
      'guest-token',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      areas: const ['salon'],
      scopes: const ['light'],
      httpClient: client,
    );
    await home.start();
    expect(home.status, HaStatus.connected);
    expect(home.esAdmin, isFalse);
    expect(home.devices.map((e) => e.id), containsAll(['light.uno', 'light.dos']));
    expect(home.areaOf('light.uno'), 'salon');
    expect(home.areas.single.name, 'Salón');

    await home.service('light', 'turn_off', {
      'entity_id': ['light.uno', 'light.dos'],
      'transition': 1,
    });
    expect(acciones, hasLength(2));
    expect(acciones.map((a) => a['entity_id']), ['light.uno', 'light.dos']);
    expect(acciones.first['service'], 'turn_off');
    expect(acciones.first['data'], {'transition': 1});
    home.dispose();
  });

  test('401 marca la sesión guest como caducada', () async {
    final client = MockClient((_) async => http.Response('', 401));
    final home = HaHome.guest(
      Uri.parse('https://gateway.example'),
      'expired',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      areas: const ['salon'],
      scopes: const ['light'],
      httpClient: client,
    );
    await home.start();
    expect(home.status, HaStatus.error);
    expect(home.error, isNotEmpty);
    home.dispose();
  });
}
