import 'dart:convert';

import 'package:flutter_application_1/installer/install_api_client.dart';
import 'package:flutter_application_1/installer/installer_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('bootstrap usa ruta y JSON canónicos sin bearer', () async {
    late http.Request request;
    final client = InstallApiClient(
      baseUrl: () => 'https://192.168.1.20',
      accessToken: () => 'must-not-be-sent',
      httpClient: MockClient((value) async {
        request = value;
        return http.Response(
          jsonEncode({'session_token': 'scoped-session'}),
          201,
        );
      }),
    );

    final token = await client.bootstrap(
      boxId: 'box_123',
      claimCode: 'AUREFACTORYCODE000000000001',
      identity: 'tech-1',
      pin: '739201',
    );

    expect(token, 'scoped-session');
    expect(request.url.path, '/api/aure/v1/install/bootstrap');
    expect(request.headers, isNot(contains('authorization')));
    expect(jsonDecode(request.body), {
      'box_id': 'box_123',
      'claim_code': 'AUREFACTORYCODE000000000001',
      'identity': 'tech-1',
      'pin': '739201',
    });
  });

  test('mutación prepara, muestra mensaje y confirma con token', () async {
    final requests = <http.Request>[];
    final client = InstallApiClient(
      baseUrl: () => 'https://casa.test',
      accessToken: () => 'scoped-session',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (requests.length == 1) {
          return http.Response(
            jsonEncode({
              'id': 'operation-1',
              'confirmation_token': 'confirm-1',
              'summary': 'Descubrir',
              'message': 'Abrir descubrimiento de dispositivos',
            }),
            201,
          );
        }
        return http.Response(
            jsonEncode({
              'result': {'devices': []}
            }),
            200);
      }),
    );
    String? shownMessage;

    await client.discover(
      protocol: 'zigbee',
      confirm: (operation) async {
        shownMessage = operation.message;
        return true;
      },
    );

    expect(requests, hasLength(2));
    expect(requests[0].url.path, '/api/aure/v1/install/discover');
    expect(requests[0].headers['authorization'], 'Bearer scoped-session');
    expect(requests[0].headers['idempotency-key'], isNotEmpty);
    expect(jsonDecode(requests[0].body), {
      'action': 'prepare',
      'kind': 'discover',
      'payload': {'protocol': 'zigbee', 'seconds': 240},
    });
    expect(shownMessage, 'Abrir descubrimiento de dispositivos');
    expect(jsonDecode(requests[1].body), {
      'action': 'confirm',
      'operation_id': 'operation-1',
      'confirmation_token': 'confirm-1',
    });
  });

  test('progress usa documento y revisión canónicos del servidor', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = InstallApiClient(
      baseUrl: () => 'https://casa.test',
      accessToken: () => 'scoped-session',
      httpClient: MockClient((request) async {
        if (request.body.isNotEmpty) {
          bodies
              .add(Map<String, dynamic>.from(jsonDecode(request.body) as Map));
        }
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'id': 'box_123',
              'revision': 8,
              'updated_at': 1700000000.5,
              'step': 'rooms',
            }),
            200,
          );
        }
        if (bodies.length == 1) {
          return http.Response(
            jsonEncode({
              'id': 'progress-1',
              'confirmation_token': 'confirm-progress',
              'summary': 'Guardar',
              'message': 'Guardar el progreso de instalación',
            }),
            201,
          );
        }
        if (bodies.length == 2) {
          return http.Response(
            jsonEncode({
              'result': {'revision': 8, 'updated_at': 1700000000.5},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'id': 'box_123',
            'revision': 8,
            'updated_at': 1700000000.5,
            'step': 'rooms',
          }),
          200,
        );
      }),
    );

    final saved = await client.saveProgress(
      const InstallSession(
        id: 'box_123',
        revision: 7,
        step: InstallStep.rooms,
      ),
      (_) async => true,
    );

    final payload = bodies.first['payload'] as Map<String, dynamic>;
    expect(payload['revision'], 7);
    expect(payload['document'], isNot(contains('revision')));
    expect(payload['document'], isNot(contains('updated_at')));
    expect(saved.revision, 8);
    expect(saved.updatedAt,
        DateTime.fromMillisecondsSinceEpoch(1700000000500, isUtc: true));
  });

  test('status GET parsea revisión y timestamp Unix', () async {
    late http.Request request;
    final client = InstallApiClient(
      baseUrl: () => 'https://casa.test/prefix/',
      accessToken: () => 'scoped-session',
      httpClient: MockClient((value) async {
        request = value;
        return http.Response(
          jsonEncode({
            'id': 'box_123',
            'base_url': 'https://casa.test',
            'revision': 12,
            'updated_at': 1700000001.0,
          }),
          200,
        );
      }),
    );

    final status = await client.status();

    expect(request.method, 'GET');
    expect(request.url.path, '/api/aure/v1/install/status');
    expect(status.revision, 12);
    expect(status.updatedAt,
        DateTime.fromMillisecondsSinceEpoch(1700000001000, isUtc: true));
  });

  test('handover fuerza soporte desactivado', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = InstallApiClient(
      baseUrl: () => 'https://casa.test',
      accessToken: () => 'scoped-session',
      httpClient: MockClient((request) async {
        bodies.add(Map<String, dynamic>.from(jsonDecode(request.body) as Map));
        if (bodies.length == 1) {
          return http.Response(
            jsonEncode({
              'id': 'handover-1',
              'confirmation_token': 'confirm-handover',
              'summary': 'Entregar',
              'message': 'Crear invitación y cerrar acceso',
            }),
            201,
          );
        }
        return http.Response(
          jsonEncode({
            'result': {
              'owner_invitation': {
                'version': 1,
                'base_url': 'https://aure.local',
                'box_id': 'box_123',
                'token': 'owner-one-use',
              }
            }
          }),
          200,
        );
      }),
    );

    final invitation = await client.handover(confirm: (_) async => true);
    expect(invitation.token, 'owner-one-use');
    expect((bodies.first['payload'] as Map)['support_allowed'], isFalse);
  });

  test('rechaza redirecciones en lugar de seguirlas', () async {
    final client = InstallApiClient(
      baseUrl: () => 'https://casa.test',
      accessToken: () => 'scoped-session',
      httpClient: MockClient((_) async => http.Response(
            '',
            302,
            headers: {'location': 'https://evil.test/collect'},
          )),
    );

    expect(
      client.status,
      throwsA(
        isA<InstallApiException>().having(
          (error) => error.message,
          'message',
          contains('Redirección'),
        ),
      ),
    );
  });
}
