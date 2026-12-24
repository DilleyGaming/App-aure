import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_application_1/i18n.dart';

HaHome casaCon(
  Future<http.Response> Function(http.Request) responder, {
  Duration timeout = const Duration(seconds: 8),
}) {
  final home = HaHome(
    const ['http://homeassistant.local:8123'],
    'token-prueba',
    clienteHttp: MockClient(responder),
    timeoutServicio: timeout,
    timeoutEstado: const Duration(milliseconds: 10),
  );
  addTearDown(home.dispose);
  return home;
}

void main() {
  setUp(() => I18n.i.idioma = Idioma.es);

  group('service', () {
    test('el tiempo máximo por defecto es de 8 segundos', () {
      final home = casaCon((_) async => http.Response('{}', 200));
      expect(home.timeoutServicio, const Duration(seconds: 8));
    });

    for (final codigo in [200, 201]) {
      test('$codigo es éxito', () async {
        final home = casaCon((_) async => http.Response('{}', codigo));

        final ok = await home
            .service('light', 'turn_on', {'entity_id': 'light.salon'});

        expect(ok, isTrue);
        expect(home.avisoOrden.value, isNull);
      });
    }

    test('401 distingue falta de permiso y no reintenta', () async {
      var ordenesPost = 0;
      final home = casaCon((peticion) async {
        if (peticion.method == 'POST') ordenesPost++;
        return http.Response('{}', 401);
      });
      home.entities['light.salon'] = const HaEntity(
        'light.salon',
        'off',
        {'friendly_name': 'luz del salón'},
      );

      final ok =
          await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.sinPermiso);
      expect(home.avisoOrden.value?.texto,
          'No tienes permiso para encender la luz del salón.');
    });

    test('400 se clasifica como fallo del aparato', () async {
      var ordenesPost = 0;
      final home = casaCon((peticion) async {
        if (peticion.method == 'POST') ordenesPost++;
        return http.Response('{}', 400);
      });

      final ok =
          await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.aparato);
    });

    test('500 distingue fallo del aparato y no reintenta', () async {
      var ordenesPost = 0;
      final home = casaCon((peticion) async {
        if (peticion.method == 'POST') ordenesPost++;
        return http.Response('{}', 500);
      });
      home.entities['light.salon'] = const HaEntity(
        'light.salon',
        'off',
        {'friendly_name': 'luz del salón'},
      );

      final ok =
          await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.aparato);
      expect(
        home.avisoOrden.value?.texto,
        'No he podido encender la luz del salón. Inténtalo otra vez.',
      );
    });

    test('202 no cuenta como éxito', () async {
      final home = casaCon((_) async => http.Response('{}', 202));

      final ok =
          await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isFalse);
      expect(home.avisoOrden.value?.motivo, FalloOrden.aparato);
    });

    test('sin conexión se distingue y no reintenta', () async {
      var ordenesPost = 0;
      final home = casaCon((peticion) async {
        if (peticion.method == 'POST') ordenesPost++;
        throw const SocketException('sin red');
      });

      final ok =
          await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.sinConexion);
      expect(home.avisoOrden.value?.texto, contains('Sin conexión'));
    });

    test('tiempo agotado a los 8 segundos se distingue y no reintenta',
        () async {
      var ordenesPost = 0;
      final home = casaCon(
        (peticion) {
          if (peticion.method == 'POST') ordenesPost++;
          return Completer<http.Response>().future;
        },
        timeout: const Duration(milliseconds: 10),
      );

      final ok =
          await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.tiempoAgotado);
      expect(home.avisoOrden.value?.texto, contains('ha tardado demasiado'));
    });

    test('tras timeout relee el estado porque la orden pudo haberse aplicado',
        () async {
      final home = casaCon(
        (peticion) async {
          if (peticion.method == 'POST') {
            await Future<void>.delayed(const Duration(milliseconds: 30));
            return http.Response('{}', 200);
          }
          if (peticion.method == 'GET' &&
              peticion.url.path == '/api/states/light.salon') {
            return http.Response(
              '{"entity_id":"light.salon","state":"on","attributes":{"friendly_name":"luz del salón"}}',
              200,
            );
          }
          return http.Response('{}', 404);
        },
        timeout: const Duration(milliseconds: 10),
      );
      const realAnterior = HaEntity(
        'light.salon',
        'off',
        {'friendly_name': 'luz del salón'},
      );
      home.entities[realAnterior.id] = realAnterior;

      await home.toggle(realAnterior);

      expect(home.avisoOrden.value?.motivo, FalloOrden.tiempoAgotado);
      expect(home.entities[realAnterior.id]?.state, 'on');
    });

    test('un toggle fallido vuelve al estado real leído de Home Assistant',
        () async {
      final home = casaCon((peticion) async {
        if (peticion.method == 'POST') return http.Response('{}', 500);
        if (peticion.method == 'GET' &&
            peticion.url.path == '/api/states/light.salon') {
          return http.Response(
            '{"entity_id":"light.salon","state":"on","attributes":{"friendly_name":"luz del salón"}}',
            200,
          );
        }
        return http.Response('{}', 404);
      });
      const real = HaEntity(
        'light.salon',
        'off',
        {'friendly_name': 'luz del salón'},
      );
      home.entities[real.id] = real;

      await home.toggle(real);

      expect(home.entities[real.id]?.state, 'on');
    });

    test(
        'cerrar la sesión durante una orden pendiente no usa el aviso destruido',
        () async {
      final respuesta = Completer<http.Response>();
      final home = HaHome(
        const ['http://homeassistant.local:8123'],
        'token-prueba',
        clienteHttp: MockClient((peticion) {
          if (peticion.method == 'POST') return respuesta.future;
          return Future.value(http.Response('{}', 500));
        }),
        timeoutServicio: const Duration(seconds: 1),
        timeoutEstado: const Duration(milliseconds: 10),
      );

      final resultado =
          home.service('light', 'turn_on', {'entity_id': 'light.salon'});
      await Future<void>.delayed(Duration.zero);
      home.dispose();
      respuesta.complete(http.Response('{}', 500));

      await expectLater(resultado, completion(isFalse));
    });

    test('mensajes disponibles en español, inglés y árabe', () async {
      final home = casaCon((_) async => http.Response('{}', 500));
      home.entities['light.salon'] = const HaEntity(
        'light.salon',
        'off',
        {'friendly_name': 'luz del salón'},
      );

      I18n.i.idioma = Idioma.es;
      await home.service('light', 'turn_on', {'entity_id': 'light.salon'});
      expect(home.avisoOrden.value?.texto, startsWith('No he podido'));

      I18n.i.idioma = Idioma.en;
      await home.service('light', 'turn_on', {'entity_id': 'light.salon'});
      expect(home.avisoOrden.value?.texto, startsWith('I couldn’t'));

      I18n.i.idioma = Idioma.ar;
      await home.service('light', 'turn_on', {'entity_id': 'light.salon'});
      expect(home.avisoOrden.value?.texto, contains('تعذر'));
    });
  });

  group('ya', () {
    test('una cerradura espera el resultado y avisa si Home Assistant rechaza',
        () async {
      var ordenesPost = 0;
      final home = casaCon((peticion) async {
        if (peticion.method == 'POST') ordenesPost++;
        return http.Response('{}', 401);
      });
      home.entities['lock.entrada'] = const HaEntity(
        'lock.entrada',
        'locked',
        {'friendly_name': 'puerta de entrada'},
      );

      final ok = await home.ya('lock', 'unlock', {'entity_id': 'lock.entrada'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.sinPermiso);
    });

    test('cerraduras, puertas, garaje y alarma requieren respuesta', () {
      expect(HaHome.esAccionSensible('lock', {'entity_id': 'lock.entrada'}),
          isTrue);
      expect(
          HaHome.esAccionSensible(
              'cover', {'entity_id': 'cover.puerta_garaje'}),
          isTrue);
      expect(
          HaHome.esAccionSensible(
              'switch', {'entity_id': 'switch.puerta_entrada'}),
          isTrue);
      expect(
          HaHome.esAccionSensible(
              'alarm_control_panel', {'entity_id': 'alarm_control_panel.casa'}),
          isTrue);
    });

    test('el mando de la tele puede seguir sin esperar', () {
      expect(HaHome.esAccionSensible('remote', {'entity_id': 'remote.sony'}),
          isFalse);
    });
  });
}
