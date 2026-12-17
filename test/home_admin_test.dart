import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_application_1/home_admin.dart';

void main() {
  test('serializa acciones y exige confirmación válida', () {
    expect(
      HomeAdminAction.setAliases('light.pasillo', ['entrada', 'recibidor'])
          .toJson(),
      {
        'type': 'set_aliases',
        'entity_id': 'light.pasillo',
        'aliases': ['entrada', 'recibidor'],
      },
    );
    expect(
      () => HomeAdminPrepared.fromJson({'status': 'applied'}),
      throwsFormatException,
    );
  });

  test('usa el token HA actual contra el proxy y nunca un secreto de adaptador',
      () async {
    var token = 'ha-uno';
    final requests = <http.Request>[];
    final client = HomeAdminClient(
      baseUrl: () => 'https://casa.example',
      homeAssistantToken: () => token,
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/prepare')) {
          return http.Response(
            jsonEncode({
              'status': 'confirmation_required',
              'message': '¿Lo aplico?',
              'confirmation_token': 'confirmacion',
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'status': 'applied'}), 200);
      }),
    );

    final prepared = await client
        .prepare(HomeAdminAction.renameDevice('light.pasillo', 'Entrada'));
    token = 'ha-renovado';
    final applied = await client.confirm(prepared.confirmationToken);

    expect(applied.changed, isTrue);
    expect(requests[0].url.path, '/api/aure/v1/home/admin/prepare');
    expect(requests[0].headers['authorization'], 'Bearer ha-uno');
    expect(requests[1].headers['authorization'], 'Bearer ha-renovado');
    expect(requests.expand((r) => r.headers.keys),
        isNot(contains('x-aure-person')));
    expect(requests.expand((r) => r.headers.keys),
        isNot(contains('x-home-assistant-token')));
  });

  test('propaga el rechazo del proxy', () async {
    final client = HomeAdminClient(
      baseUrl: () => 'https://casa.example',
      homeAssistantToken: () => 'ha',
      httpClient: MockClient((_) async =>
          http.Response(jsonEncode({'detail': 'Solo propietarios'}), 403)),
    );
    await expectLater(
      client.prepare(HomeAdminAction.createArea('Terraza')),
      throwsA(isA<HomeAdminException>()
          .having((e) => e.statusCode, 'statusCode', 403)),
    );
  });
}
