import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/casa_viva/vivienda.dart';
import 'package:flutter_application_1/i18n.dart';
import 'package:flutter_application_1/i18n.dart' as i18n show t;
import 'package:flutter_application_1/main.dart';
import 'package:flutter_application_1/permisos.dart';
import 'package:flutter_application_1/screens/shell.dart';

final _paquete = File('casas/aure-casa-dani.jpg');

/// Un Home Assistant de mentira, en la propia prueba.
class CasaFalsa {
  late final HttpServer servidor;
  final registro = <String>[];
  final _oyentes = <String, (WebSocket, int)>{};

  void manda(String tipo, Map<String, dynamic> datos) {
    final o = _oyentes[tipo]!;
    o.$1.add(jsonEncode({'id': o.$2, 'type': 'event', 'event': {'event_type': tipo, 'data': datos}}));
  }

  final estados = {
    'light.innr_rb_282_c': ['off', 'Luz de verdad'],
    'light.luz_dormitorio': ['on', 'Lámpara de verdad'],
    'remote.sony_kd_43xh8596': ['off', 'Tele de verdad'],
  };

  Map<String, dynamic> estado(String k) => {
        'entity_id': k,
        'state': estados[k]![0],
        'attributes': {'friendly_name': estados[k]![1], 'supported_color_modes': ['brightness'], 'brightness': 180},
      };

  Future<void> abrir() async {
    servidor = await HttpServer.bind('127.0.0.1', 0);
    servidor.listen((r) async {
      final ruta = r.uri.path;
      if (ruta == '/api/websocket') {
        registro.add('conecta');
        final ws = await WebSocketTransformer.upgrade(r);
        ws.add(jsonEncode({'type': 'auth_required'}));
        ws.listen((raw) {
          final d = jsonDecode(raw as String) as Map<String, dynamic>;
          final id = d['id'], tipo = d['type'] as String;
          if (tipo == 'auth') return ws.add(jsonEncode({'type': 'auth_ok'}));
          Object? res;
          var ok = true;
          switch (tipo) {
            case 'subscribe_events':
              _oyentes[d['event_type'] as String] = (ws, id as int);
            case 'auth/current_user':
              res = {'id': 'u', 'name': 'Prueba', 'is_admin': true, 'is_owner': true};
            case 'get_states':
              res = [for (final k in estados.keys) estado(k)];
            case 'config/area_registry/list':
              res = [
                {'area_id': 'salon', 'name': 'Salón'},
                {'area_id': 'pasillo', 'name': 'Pasillo'},
              ];
            case 'config/entity_registry/list':
              res = [
                {'entity_id': 'light.innr_rb_282_c', 'area_id': 'pasillo'},
                {'entity_id': 'light.luz_dormitorio', 'area_id': 'salon'},
              ];
            case 'config/device_registry/list':
              res = <Object>[];
            case 'call_service':
              registro.add('orden ${d['domain']}.${d['service']} ${jsonEncode(d['service_data'])}');
            default:
              ok = false;
          }
          ws.add(jsonEncode({'id': id, 'type': 'result', 'success': ok, if (ok) 'result': res else 'error': {'code': 'x', 'message': tipo}}));
        }, onDone: () => registro.add('desconecta'));
        return;
      }
      if (ruta == '/media/local/aure-casa.jpg') {
        registro.add('dibujo');
        r.response.add(_paquete.readAsBytesSync());
        await r.response.close();
        return;
      }
      Object? cuerpo;
      if (ruta == '/auth/login_flow') cuerpo = {'type': 'form', 'flow_id': 'f', 'step_id': 'init'};
      if (ruta == '/auth/login_flow/f') cuerpo = {'type': 'create_entry', 'result': 'codigo'};
      if (ruta == '/api/states') cuerpo = [for (final k in estados.keys) estado(k)];
      if (ruta == '/api/' || ruta == '/api/config') cuerpo = {'message': 'API running.', 'location_name': 'Mi casa'};
      if (ruta == '/auth/token') {
        registro.add('entra');
        cuerpo = {'access_token': 'prueba', 'refresh_token': 'prueba-r', 'expires_in': 1800};
      }
      r.response.statusCode = cuerpo == null ? 404 : 200;
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(cuerpo ?? {}));
      await r.response.close();
    });
  }
}

String tr(String clave) => i18n.t(clave);

void main() {
  testWidgets('entrar en casa, ver la villa y volver sin contraseña', (t) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(824, 1830);
    addTearDown(t.view.reset);
    HttpOverrides.global = null;
    final guardado = <String, String?>{'bienvenida_vista': '1', 'modo_dispositivo': 'movil'};
    final mensajero = t.binding.defaultBinaryMessenger;
    // Los servicios del teléfono (avisos, voz, pantalla encendida…) contestan que sí y ya está.
    mensajero.allMessagesHandler = (canal, manejador, mensaje) {
      if (manejador != null) return manejador(mensaje);
      if (canal.startsWith('flutter/')) return mensajero.delegate.send(canal, mensaje);
      if (canal.startsWith('dev.flutter.pigeon')) return Future.value(const StandardMessageCodec().encodeMessage(<Object?>[null]));
      return Future.value(const StandardMethodCodec().encodeSuccessEnvelope(null));
    };
    addTearDown(() => mensajero.allMessagesHandler = null);
    const almacen = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    mensajero.setMockMethodCallHandler(almacen, (c) async {
      final a = (c.arguments as Map?) ?? {};
      switch (c.method) {
        case 'read':
          return guardado[a['key']];
        case 'write':
          guardado[a['key'] as String] = a['value'] as String?;
        case 'delete':
          guardado.remove(a['key']);
        case 'readAll':
          return guardado;
        case 'containsKey':
          return guardado.containsKey(a['key']);
      }
      return null;
    });
    final casa = CasaFalsa();
    await t.runAsync(casa.abrir);
    I18n.i.idioma = Idioma.es;
    final errores = <String>[];

    Future<void> espera([int veces = 12]) async {
      for (var i = 0; i < veces; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await t.pump(const Duration(milliseconds: 120));
      }
    }

    String pantalla() => [for (final e in find.byType(Text).evaluate()) (e.widget as Text).data ?? ''].where((x) => x.isNotEmpty).take(60).join(' | ');
    Future<void> toca(String texto) async {
      final f = find.text(texto);
      expect(f, findsWidgets, reason: 'No está "$texto" en: ${pantalla()}\n$errores');
      await t.ensureVisible(f.last);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(f.last, warnIfMissed: false);
      await espera();
    }

    await t.pumpWidget(const AureApp());
    await espera(25);
    final campos = find.byType(TextField);
    expect(campos, findsAtLeast(3), reason: '${pantalla()}\n$errores');
    await t.enterText(campos.at(0), 'http://127.0.0.1:${casa.servidor.port}');
    await t.enterText(campos.at(1), 'prueba');
    await t.enterText(campos.at(2), 'prueba');
    await espera(3);
    await toca(I18n.i.idioma == Idioma.es ? 'Conectar con mi casa' : 'Connect to my home');
    await espera(20);
    if (find.text(tr('priv.acepto')).evaluate().isNotEmpty) await toca(tr('priv.acepto'));
    await espera(15);
    // ignore: avoid_print
    print('EN CASA: ${pantalla()}\n${casa.registro}');
    final sesion = Map<String, String?>.from(guardado);
    final entradas = casa.registro.where((x) => x == 'entra').length;
    expect(sesion.values.any((v) => (v ?? '').contains('prueba-r')), isTrue, reason: '${sesion.keys}');
    expect(pantalla().contains('Prueba'), isTrue, reason: pantalla());
    expect(Muestra.volver, isNull);

    // Por Ajustes, como lo hará él.
    expect(find.text(tr('nav.ajustes')).evaluate().isNotEmpty || find.byIcon(Icons.person_outline).evaluate().isNotEmpty, isTrue, reason: pantalla());
    await t.tap(find.text(tr('nav.ajustes')).evaluate().isEmpty ? find.byIcon(Icons.person_outline).last : find.text(tr('nav.ajustes')).last, warnIfMissed: false);
    await espera();
    await toca(tr('viva.verVilla'));
    await espera(10);
    // ignore: avoid_print
    print('EN LA VILLA: ${pantalla()}');
    expect(find.text(tr('estancia.piscina')), findsWidgets);
    expect(casa.registro.where((x) => x == 'desconecta'), isEmpty, reason: 'su casa sigue conectada detrás');
    await toca(tr('plano.titulo'));
    await toca(tr('luces.apagar'));
    await toca(tr('estancia.terraza'));
    expect(casa.registro.where((x) => x.startsWith('orden')), isEmpty, reason: 'nada de la villa llega a su casa: ${casa.registro}');

    expect(find.text(tr('nav.ajustes')).evaluate().isNotEmpty || find.byIcon(Icons.person_outline).evaluate().isNotEmpty, isTrue, reason: pantalla());
    await t.tap(find.text(tr('nav.ajustes')).evaluate().isEmpty ? find.byIcon(Icons.person_outline).last : find.text(tr('nav.ajustes')).last, warnIfMissed: false);
    await espera();
    expect(find.text(tr('dir.titulo')), findsNothing, reason: 'desde la villa no se tocan los datos de su casa');
    expect(find.text(tr('casas.titulo')), findsNothing);
    await toca(tr('villa.volver'));
    await espera(10);
    // ignore: avoid_print
    print('DE VUELTA: ${pantalla()}');
    expect(find.text(tr('estancia.piscina')), findsNothing);
    expect(find.text(tr('conectar.boton')), findsNothing, reason: 'no pide la contraseña');
    expect(pantalla(), contains('Prueba'));
    expect(casa.registro.where((x) => x == 'conecta').length, 1, reason: 'ni siquiera ha tenido que volver a conectar: ${casa.registro}');
    expect(casa.registro.where((x) => x == 'entra').length, entradas);
    for (final k in sesion.keys.where((k) => k.contains('token') || k.contains('casa') || k.contains('url'))) {
      expect(guardado[k], sesion[k], reason: k);
    }
    // ignore: avoid_print
    print('REGISTRO: ${casa.registro}\nERRORES: ${errores.map((e) => e.split('\n').first).toSet()}');
    // De vuelta, su casa sigue avisando: las tarjetas de permiso le llegan.
    casa.manda('aure_permiso_solicitado', {'id': 'p1', 'accion': 'pedir', 'titulo': 'Prueba de permiso', 'detalle': 'Prueba', 'servicio': 'pizza', 'coste': 10});
    await espera();
    // ignore: avoid_print
    print('PERMISOS: ${PermisosStore.i.pendientes.length}');
    expect(PermisosStore.i.pendientes, isNotEmpty, reason: 'los permisos de su casa llegan después de volver');
    final suya = t.widget<Shell>(find.byType(Shell)).home;
    await t.pumpWidget(const SizedBox());
    suya.dispose();
    await espera(10);
    await t.pump(const Duration(seconds: 90));
    await t.runAsync(() => casa.servidor.close(force: true));
  }, skip: !_paquete.existsSync());
}
