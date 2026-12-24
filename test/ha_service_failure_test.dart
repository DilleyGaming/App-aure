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
  Future<String?> Function(String base)? renovar,
  DateTime Function()? ahora,
}) {
  final home = HaHome(
    const ['http://homeassistant.local:8123'],
    'token-prueba',
    renovar: renovar,
    clienteHttp: MockClient(responder),
    timeoutServicio: timeout,
    timeoutEstado: const Duration(milliseconds: 10),
    ahora: ahora,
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

    test('401 renueva y repite una sola vez; después 200 es éxito', () async {
      var ordenesPost = 0;
      var renovaciones = 0;
      final home = casaCon(
        (peticion) async {
          if (peticion.method == 'GET') return http.Response('[]', 200);
          ordenesPost++;
          if (ordenesPost == 1) return http.Response('{}', 401);
          expect(peticion.headers['authorization'], 'Bearer token-renovado');
          return http.Response('{}', 200);
        },
        renovar: (_) async {
          renovaciones++;
          return 'token-renovado';
        },
      );

      final ok = await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isTrue);
      expect(ordenesPost, 2);
      expect(renovaciones, 1);
      expect(home.avisoOrden.value, isNull);
    });

    test('401 dos veces avisa sesión caducada y no hace un tercer POST', () async {
      var ordenesPost = 0;
      var renovaciones = 0;
      final home = casaCon(
        (peticion) async {
          if (peticion.method == 'POST') ordenesPost++;
          return http.Response('{}', 401);
        },
        renovar: (_) async {
          renovaciones++;
          return 'token-renovado';
        },
      );

      final ok = await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isFalse);
      expect(ordenesPost, 2);
      expect(renovaciones, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.sesionCaducada);
      expect(home.avisoOrden.value?.texto, 'Tu sesión ha caducado. Vuelve a entrar.');
    });

    test('401 sin renovación disponible avisa sesión caducada y no repite', () async {
      var ordenesPost = 0;
      final home = casaCon((peticion) async {
        if (peticion.method == 'POST') ordenesPost++;
        return http.Response('{}', 401);
      });

      final ok = await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.sesionCaducada);
      expect(home.avisoOrden.value?.texto, 'Tu sesión ha caducado. Vuelve a entrar.');
    });

    test('403 es falta de permiso y no renueva ni repite', () async {
      var ordenesPost = 0;
      var renovaciones = 0;
      final home = casaCon(
        (peticion) async {
          if (peticion.method == 'POST') ordenesPost++;
          return http.Response('{}', 403);
        },
        renovar: (_) async {
          renovaciones++;
          return 'token-renovado';
        },
      );
      home.entities['light.techo'] = const HaEntity(
        'light.techo',
        'off',
        {'friendly_name': 'Techo'},
      );

      final ok = await home.service('light', 'turn_on', {'entity_id': 'light.techo'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(renovaciones, 0);
      expect(home.avisoOrden.value?.motivo, FalloOrden.sinPermiso);
      expect(home.avisoOrden.value?.texto, 'No tienes permiso para encender "Techo".');
    });

    test('al reanudar solo renueva si han pasado veinte minutos', () async {
      var ahora = DateTime(2026, 12, 24, 10);
      var renovaciones = 0;
      final home = casaCon(
        (_) async => http.Response('[]', 200),
        ahora: () => ahora,
        renovar: (_) async {
          renovaciones++;
          return 'token-$renovaciones';
        },
      );

      expect(await home.renovarSiNecesario(), isTrue);
      ahora = ahora.add(const Duration(minutes: 19));
      expect(await home.renovarSiNecesario(), isTrue);
      expect(renovaciones, 1);
      ahora = ahora.add(const Duration(minutes: 2));
      expect(await home.renovarSiNecesario(), isTrue);
      expect(renovaciones, 2);
    });

    test('renovaciones concurrentes comparten una sola petición', () async {
      var renovaciones = 0;
      final respuesta = Completer<String?>();
      final home = casaCon(
        (_) async => http.Response('[]', 200),
        renovar: (_) {
          renovaciones++;
          return respuesta.future;
        },
      );

      final primera = home.renovarSiNecesario();
      final segunda = home.renovarSiNecesario();
      await Future<void>.delayed(Duration.zero);
      expect(renovaciones, 1);
      respuesta.complete('token-compartido');

      expect(await Future.wait([primera, segunda]), [isTrue, isTrue]);
      expect(renovaciones, 1);
    });

    test('dos 401 antiguos desfasados reutilizan la misma renovación', () async {
      var ordenesPost = 0;
      var antiguas = 0;
      var renovaciones = 0;
      final segunda401 = Completer<http.Response>();
      final home = casaCon(
        (peticion) async {
          if (peticion.method == 'GET') return http.Response('[]', 200);
          ordenesPost++;
          if (peticion.headers['authorization'] == 'Bearer token-prueba') {
            antiguas++;
            if (antiguas == 2) return segunda401.future;
            return http.Response('{}', 401);
          }
          return http.Response('{}', 200);
        },
        renovar: (_) async {
          renovaciones++;
          return 'token-compartido';
        },
      );

      final primera = home.service('light', 'turn_on', {'entity_id': 'light.uno'});
      final segunda = home.service('light', 'turn_on', {'entity_id': 'light.dos'});
      await Future<void>.delayed(Duration.zero);
      expect(renovaciones, 1);
      segunda401.complete(http.Response('{}', 401));

      expect(await Future.wait([primera, segunda]), [isTrue, isTrue]);
      expect(ordenesPost, 4);
      expect(renovaciones, 1);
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
        'No he podido encender "luz del salón". Inténtalo otra vez.',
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

    test('timeout desconocido avisa sin afirmar que la orden falló y no repite',
        () async {
      var ordenesPost = 0;
      final home = casaCon(
        (peticion) {
          if (peticion.method == 'POST') ordenesPost++;
          return Completer<http.Response>().future;
        },
        timeout: const Duration(milliseconds: 10),
      );

      final ok = await home.service('light', 'turn_on', {'entity_id': 'light.salon'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.tiempoAgotado);
      expect(
        home.avisoOrden.value?.texto,
        'La casa está tardando. Mira si se ha encendido antes de repetir.',
      );
    });

    test('tras timeout confirmado como aplicado no muestra aviso ni repite',
        () async {
      var ordenesPost = 0;
      final home = casaCon(
        (peticion) async {
          if (peticion.method == 'POST') {
            ordenesPost++;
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

      final ok = await home.service(
        'light',
        'turn_on',
        {'entity_id': realAnterior.id},
        estadoAnterior: {realAnterior.id: realAnterior},
      );

      expect(ok, isTrue);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value, isNull);
      expect(home.entities[realAnterior.id]?.state, 'on');
    });

    test('timeout sensible no confirmado avisa y nunca repite', () async {
      var ordenesPost = 0;
      final home = casaCon(
        (peticion) {
          if (peticion.method == 'POST') ordenesPost++;
          return Completer<http.Response>().future;
        },
        timeout: const Duration(milliseconds: 10),
      );

      final ok = await home.service('lock', 'unlock', {'entity_id': 'lock.entrada'});

      expect(ok, isFalse);
      expect(ordenesPost, 1);
      expect(home.avisoOrden.value?.motivo, FalloOrden.tiempoAgotado);
      expect(home.avisoOrden.value?.texto, isNotEmpty);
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
      expect(home.avisoOrden.value?.motivo, FalloOrden.sesionCaducada);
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
