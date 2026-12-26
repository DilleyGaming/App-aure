import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flutter_application_1/casa_viva/casa_viva_view.dart';
import 'package:flutter_application_1/casa_viva/estancia_viva.dart';
import 'package:flutter_application_1/casa_viva/mandos.dart';
import 'package:flutter_application_1/casa_viva/mandos_villa.dart';
import 'package:flutter_application_1/casa_viva/modos.dart';
import 'package:flutter_application_1/casa_viva/paquete.dart';
import 'package:flutter_application_1/casa_viva/tele.dart';
import 'package:flutter_application_1/casa_viva/vivienda.dart';
import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_application_1/i18n.dart';
import 'package:flutter_application_1/pantalla.dart';
import 'package:flutter_application_1/casa_viva/luces_casa.dart';
import 'package:flutter_application_1/casa_viva/panel_estancia.dart';
import 'package:flutter_application_1/casa_viva/plantas.dart';
import 'package:flutter_application_1/perfil.dart';
import 'package:flutter_application_1/screens/casa_extra.dart';
import 'package:flutter_application_1/screens/connect.dart';
import 'package:flutter_application_1/screens/home.dart';
import 'package:flutter_application_1/screens/mando_tele.dart';
import 'package:flutter_application_1/screens/rooms.dart';
import 'package:flutter_application_1/screens/scenes.dart';
import 'package:flutter_application_1/theme.dart';

Future<void> _fuentes() async {
  for (final f in ['BodoniModa', 'Manrope', 'Jost']) {
    await (FontLoader(f)..addFont(rootBundle.load('assets/fonts/$f.ttf'))).load();
  }
  await (FontLoader('AppsTele')..addFont(rootBundle.load('assets/fonts/AppsTele.otf'))).load();
  final raiz = Platform.environment['FLUTTER_ROOT'];
  final iconos = File('$raiz/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (iconos.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(iconos.readAsBytes().then((b) => ByteData.view(b.buffer)))).load();
  }
}

Future<CasaDeMuestra> _casa(String id) async {
  final v = Viviendas.i.porId(id)!;
  final c = casaDeMuestra(v);
  await c.start();
  return c;
}

/// Una casa real para probar. No está en el repositorio público: sin ella se saltan sus pruebas.
final _paquete = File('casas/aure-casa-dani.jpg');
final _hayDani = _paquete.existsSync();

final _clave = GlobalKey();

Future<void> _foto(WidgetTester tester, String nombre, Size tam, Widget pantalla, {double escala = 2, List<Estancia> pedir = const [], List<String> toca = const []}) async {
  tester.view.devicePixelRatio = escala;
  tester.view.physicalSize = tam * escala;
  addTearDown(tester.view.reset);
  final errores = <String>[];
  final antes = FlutterError.onError;
  FlutterError.onError = (d) => errores.add(d.exceptionAsString());
  await tester.runAsync(() async {
    for (final e in pedir) {
      await Capas.i.pedir(e);
    }
  });
  await tester.pumpWidget(RepaintBoundary(
    key: _clave,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: aureTheme(),
      builder: (_, h) => Directionality(textDirection: I18n.i.direccion, child: h!),
      home: Material(color: AureColors.negro, child: pantalla),
    ),
  ));
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
    for (var k = 0; k < 14; k++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }
  for (final x in toca) {
    await tester.tap(find.text(x).first, warnIfMissed: false);
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      for (var k = 0; k < 12; k++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
    }
  }
  await tester.runAsync(() async {
    final r = _clave.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await r.toImage(pixelRatio: escala);
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    File('test/${const String.fromEnvironment('DONDE', defaultValue: 'capturas')}/$nombre.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(b!.buffer.asUint8List());
  });
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
  FlutterError.onError = antes;
  expect(errores, isEmpty, reason: nombre);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => null,
    );
    await _fuentes();
    await Viviendas.i.cargar();
    if (_hayDani) Viviendas.i.poner(PaqueteCasa.leer(_paquete.readAsBytesSync()));
  });
  setUp(() {
    I18n.i.idioma = Idioma.es;
    estanciaVista.value = null;
  });

  group('casa de muestra', () {
    test('entiende las órdenes básicas', () async {
      final c = await _casa('dani');
      expect(await c.talk('Pon el pasillo en rojo'), contains('Pasillo'));
      expect(c.entities['light.innr_rb_282_c']!.rgb!.r, greaterThan(.9));
      await c.talk('sube la luz del salón al 40%');
      expect(c.entities['light.luz_dormitorio']!.brightness, closeTo(.4, .02));
      expect(await c.talk('Enciende el aire caliente 10 minutos'), contains('10'));
      expect(c.entities['switch.dormitorio_cargador']!.isOn, isTrue);
      await c.talk('enciende la tele');
      expect(aparatoEncendido(c.entities['remote.sony_kd_43xh8596']), isTrue);
      await c.talk('Apaga todo');
      expect(c.lightsOn, 0);
      expect(c.entities['switch.dormitorio_cargador']!.isOn, isFalse);
      c.dispose();
    }, skip: !_hayDani);

    test('cada casa tiene sus habitaciones y sus escenas', () async {
      final a = await _casa('dani'), b = await _casa('villa');
      expect(Viviendas.i.para(a)!.id, 'dani');
      expect(Viviendas.i.para(b)!.estancias.length, 20);
      expect(escenasDe(a).length, 6);
      a.dispose();
      b.dispose();
    }, skip: !_hayDani);

    test('el aire caliente siempre lleva apagado automático', () {
      final s = AireCaliente.configuracion('switch.x')['sequence'] as List;
      expect((s.last as Map)['action'], 'switch.turn_off');
    });
  });

  group('villa', () {
    test('sencilla no es recortada: están todas las estancias, todas las luces y todos los aparatos', () async {
      final c = await _casa('villa');
      final v = Viviendas.i.para(c)!;
      expect({for (final p in v.plantas) ...v.enPlanta(c, p).map((e) => e.id)}.length, 20);
      final luces = <String>{};
      for (final e in v.estancias) {
        final f = funcionesDe(c, v, e);
        expect(f, isNotEmpty, reason: e.id);
        expect(f.length, lessThanOrEqualTo(5), reason: '${e.id}: ${f.map((x) => x.nombre)}');
        luces.addAll(lucesDe(c, e).map((l) => l.id));
      }
      final deCasa = {for (final l in lucesDeCasa(c)) l.id};
      expect(luces, deCasa);
      final focos = [for (final id in deCasa) ...focosDe(c, c.entities[id]!).map((f) => f.id)];
      expect({...deCasa, ...focos}, {for (final e in c.entities.values) if (e.domain == 'light') e.id});
      c.dispose();
    });

    test('los ambientes dejan cada luz donde toca', () async {
      final c = await _casa('villa');
      final salon = Viviendas.i.porId('villa')!.estancias.firstWhere((e) => e.id == 'salon');
      final suave = Ambiente.suave.para(lucesDe(c, salon));
      expect(suave.entries.where((x) => x.key.id.endsWith('_techo') || x.key.id.endsWith('_focos')).every((x) => x.value == 0), isTrue);
      expect(suave.entries.where((x) => x.key.id.endsWith('_lampara')).single.value, .2);
      expect(Ambiente.nada.para(lucesDe(c, salon)).values.every((x) => x == 0), isTrue);
      c.dispose();
    });

    testWidgets('encender y apagar todas, y deshacerlo', (t) async {
      final c = (await t.runAsync(() => _casa('villa')))!;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: ListenableBuilder(listenable: c, builder: (_, __) => EncenderApagar(home: c, luces: () => lucesDeCasa(c))))));
      final antes = {for (final l in lucesDeCasa(c)) l.id: l.brightness};
      final n = c.lightsOn;
      expect(n, greaterThan(20));
      await t.tap(find.text('Apagar todas'));
      await t.pump(const Duration(milliseconds: 600));
      expect(c.lightsOn, 0);
      await t.pump(const Duration(milliseconds: 600));
      await t.tap(find.text('Deshacer'));
      await t.pump(const Duration(seconds: 1));
      expect(c.lightsOn, n);
      for (final l in lucesDeCasa(c)) {
        expect(l.brightness, closeTo(antes[l.id]!, .03), reason: l.id);
      }
      await t.pump(const Duration(seconds: 10));
      await t.tap(find.text('Encender todas'));
      await t.pump(const Duration(seconds: 1));
      expect(c.lightsOn, lucesDeCasa(c).length);
      await t.pump(const Duration(seconds: 10));
      c.dispose();
    });

    test('tiene cuatro zonas y todas sus estancias tienen planta', () {
      final v = Viviendas.i.porId('villa')!;
      expect(v.grande, isTrue);
      expect({for (final e in v.estancias) e.planta}, v.plantas.toSet());
      for (final e in v.estancias) {
        expect(e.nombre, isNot(startsWith('estancia.')), reason: e.id);
        expect(e.capas.length, lessThanOrEqualTo(10), reason: e.id);
        for (final c in e.capas) {
          for (final img in [c.img, if (c.tapada != null) c.tapada!]) {
            expect(File('assets/casa/$img.jpg').existsSync(), isTrue, reason: img);
          }
        }
        if (e.tapas.isNotEmpty) expect(e.conTapa, isTrue, reason: e.id);
      }
    });

    test('un grupo manda en sus focos y sus focos en el grupo', () async {
      final c = await _casa('villa');
      const techo = 'light.villa_salon_techo';
      expect(focosDe(c, c.entities[techo]!).length, 8);
      await c.service('light', 'turn_on', {'entity_id': techo, 'brightness_pct': 60});
      final antes = c.lightsOn;
      await c.service('light', 'turn_off', {'entity_id': techo});
      expect(c.entities['${techo}_3']!.isOn, isFalse);
      expect(c.lightsOn, antes - 1, reason: 'un grupo cuenta como una luz');
      await c.service('light', 'turn_on', {'entity_id': '${techo}_3', 'brightness_pct': 50});
      expect(c.entities[techo]!.isOn, isTrue);
      expect(c.entities[techo]!.brightness, closeTo(.5, .02));
      expect(c.devices.any((e) => e.id == '${techo}_3'), isFalse, reason: 'los focos solo se ven dentro de su grupo');
      c.dispose();
    });

    test('las escenas de la villa: piscina enciende fuera y cerrar no abre nada', () async {
      final c = await _casa('villa');
      final escenas = escenasDe(c);
      await c.service('cover', 'open_cover', {'entity_id': 'cover.villa_garaje'});
      await c.service('lock', 'unlock', {'entity_id': 'lock.villa_puerta'});
      await escenas.firstWhere((e) => e.claveTitulo == 'esc.piscina').accion(c, PerfilStore.i.prefs);
      expect(c.entities['switch.villa_fuego']!.isOn, isTrue);
      expect(c.entities['light.villa_piscina_piscina']!.rgb!.b, greaterThan(.9));
      expect(c.entities['cover.villa_garaje']!.state, 'open');
      await escenas.firstWhere((e) => e.claveTitulo == 'esc.cerrar').accion(c, PerfilStore.i.prefs);
      expect(c.lightsOn, 0);
      expect(c.entities['cover.villa_garaje']!.state, 'closed');
      expect(c.entities['cover.villa_porton']!.state, 'closed');
      expect(c.entities['lock.villa_puerta']!.state, 'locked');
      c.dispose();
    });

    testWidgets('abrir el garaje pide confirmación; cerrarlo, no', (t) async {
      final c = (await t.runAsync(() => _casa('villa')))!;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: ListenableBuilder(listenable: c, builder: (_, __) => BarraApertura(home: c, id: 'cover.villa_garaje')))));
      await t.tap(find.byType(BarraApertura));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(c.entities['cover.villa_garaje']!.state, 'closed');
      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)).last);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      expect(c.entities['cover.villa_garaje']!.state, 'open');
      await t.pump(const Duration(seconds: 4));
      await t.tap(find.byType(BarraApertura));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(AlertDialog), findsNothing);
      await t.pump(const Duration(seconds: 5));
      expect(c.entities['cover.villa_garaje']!.state, 'closed');
      c.dispose();
    });
  });

  group('la casa vive en su Home Assistant', () {
    late Uint8List paquete;
    setUpAll(() {
      // Un paquete como el de una casa real, hecho con dos habitaciones de la villa.
      final villa = ((jsonDecode(File('assets/casa/viviendas.json').readAsStringSync()) as List).first as Map).cast<String, dynamic>();
      final estancias = (villa['estancias'] as List).take(2).toList();
      final sitios = <String, List<int>>{};
      final imagenes = BytesBuilder();
      for (final e in estancias) {
        for (final c in (e as Map)['capas'] as List) {
          final b = File('assets/casa/${(c as Map)['img']}.jpg').readAsBytesSync();
          c['img'] = (c['img'] as String).split('/').last;
          sitios[c['img'] as String] = [imagenes.length, b.length];
          imagenes.add(b);
          c.remove('tapada');
        }
      }
      final indice = utf8.encode(jsonEncode({
        'formato': 1,
        'casa': {...villa, 'id': 'prueba', 'claves': ['light.de_prueba'], 'estancias': estancias},
        'imagenes': sitios,
      }));
      final largos = ByteData(8)
        ..setUint32(0, indice.length, Endian.little)
        ..setUint32(4, imagenes.length, Endian.little);
      paquete = (BytesBuilder()
            ..add([0xff, 0xd8, 0xff, 0xd9])
            ..add(imagenes.toBytes())
            ..add(indice)
            ..add(largos.buffer.asUint8List())
            ..add(ascii.encode('AURECASA')))
          .toBytes();
    });
    tearDownAll(() {
      Viviendas.i.cerrar();
      if (_hayDani) Viviendas.i.poner(PaqueteCasa.leer(_paquete.readAsBytesSync()));
    });

    HaHome casa(http.Response Function(http.Request) responde, {String url = 'http://casa-de-prueba'}) {
      final h = HaHome([url], 'sesion', clienteHttp: MockClient((r) async => responde(r)));
      h.status = HaStatus.connected;
      h.entities['light.de_prueba'] = const HaEntity('light.de_prueba', 'on', {});
      return h;
    }

    test('un archivo dañado o cualquier otra foto no rompe nada', () {
      expect(PaqueteCasa.leer(paquete)!.vivienda.estancias.length, 2);
      expect(PaqueteCasa.leer(Uint8List(0)), isNull);
      expect(PaqueteCasa.leer(Uint8List.fromList(List.filled(4000, 7))), isNull);
      expect(PaqueteCasa.leer(Uint8List.sublistView(paquete, 0, paquete.length - 40)), isNull);
      expect(PaqueteCasa.leer(Uint8List.sublistView(paquete, paquete.length ~/ 2)), isNull);
    });

    test('se trae con la sesión de la casa, se guarda, se renueva y se olvida', () async {
      final peticiones = <http.Request>[];
      var modo = 200;
      final h = casa((r) {
        peticiones.add(r);
        return modo == 200 ? http.Response.bytes(paquete, 200, headers: {'last-modified': 'Fri, 25 Dec 2026 22:00:00 GMT'}) : http.Response('', modo);
      });
      PaqueteCasa.olvidar(h);
      Viviendas.i.cerrar();
      expect(Viviendas.i.para(h), isNull);
      await Viviendas.i.abrir(h);
      expect(Viviendas.i.para(h)!.id, 'prueba');
      expect(peticiones.single.url.path, '/media/local/aure-casa.jpg');
      expect(peticiones.single.headers['Authorization'], 'Bearer sesion');
      final imagen = Viviendas.i.para(h)!.estancias.first.capas.first.img;
      expect(Viviendas.i.imagen(imagen)!.take(2), [0xff, 0xd8]);

      // Segunda vez: sale de la copia y solo pregunta si ha cambiado.
      Viviendas.i.cerrar();
      modo = 304;
      final vez = Viviendas.i.vez;
      await Viviendas.i.abrir(h);
      expect(Viviendas.i.para(h)!.id, 'prueba');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(peticiones.last.headers['If-Modified-Since'], isNotNull);
      expect(Viviendas.i.vez, vez + 1, reason: 'sin cambios no se rehace la pantalla');

      // Sin conexión o con un error, se conserva lo que había.
      modo = 500;
      await Viviendas.i.abrir(h);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(Viviendas.i.para(h)!.id, 'prueba');

      // Si se borra de la casa, vuelve la vista de siempre.
      modo = 404;
      await Viviendas.i.abrir(h);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(Viviendas.i.para(h), isNull);
      expect(PaqueteCasa.guardado(h), isNull);
      h.dispose();
    });

    test('la casa de uno no aparece en la de otro', () async {
      final a = casa((_) => http.Response.bytes(paquete, 200));
      final b = casa((_) => http.Response('', 404), url: 'http://otra-casa');
      await Viviendas.i.abrir(a);
      expect(Viviendas.i.para(a)!.id, 'prueba');
      await Viviendas.i.abrir(b);
      expect(Viviendas.i.para(b), isNull);
      PaqueteCasa.olvidar(a);
      a.dispose();
      b.dispose();
    });
  });

  group('tele', () {
    const mando = 'remote.sony_kd_43xh8596';
    HaHome casa(String estado, String? app, {String cast = 'off', String? castApp, List<http.Request>? ordenes}) {
      final h = HaHome(const ['http://casa'], 'x', clienteHttp: MockClient((r) async {
        ordenes?.add(r);
        return http.Response('[]', 200);
      }));
      h.entities[mando] = HaEntity(mando, estado, {'friendly_name': 'Mando', if (app != null) 'current_activity': app});
      h.entities['media_player.sony_kd_43xh8596'] = HaEntity('media_player.sony_kd_43xh8596', cast, {'friendly_name': 'Televisión (Cast)', if (castApp != null) 'app_name': castApp});
      h.entities['media_player.sony_kd_43xh8596_2'] = HaEntity('media_player.sony_kd_43xh8596_2', estado, const {'friendly_name': 'Televisión', 'device_class': 'tv'});
      return h;
    }

    test('manda el estado de la tele, no el del Chromecast', () {
      expect(TeleViva.puesto(casa('on', 'tv.accedo.mitele_xdk'), mando)!.nombre, 'Mediaset');
      expect(TeleViva.puesto(casa('on', 'com.netflix.ninja'), mando)!.nombre, 'Netflix');
      expect(TeleViva.puesto(casa('on', 'com.netflix.ninja'), mando)!.logo, LogosTele.netflix);
      expect(LogosTele.de('RTVE Play'), isNull, reason: 'sin logo se usa un dibujo neutro');
      expect(TeleViva.puesto(casa('on', 'YouTube'), mando)!.nombre, 'YouTube');
      expect(TeleViva.puesto(casa('on', 'Spotify', cast: 'playing', castApp: 'Spotify'), mando)!.nombre, 'Spotify');
      expect(TeleViva.puesto(casa('on', 'com.sony.dtv.tvx'), mando)!.nombre, 'TV en directo');
      expect(TeleViva.puesto(casa('on', 'com.google.android.apps.mediashell', cast: 'playing', castApp: 'Spotify'), mando)!.nombre, 'Spotify');
      expect(TeleViva.puesto(casa('on', 'com.google.android.tvlauncher'), mando)!.propia, isFalse);
      expect(TeleViva.puesto(casa('off', 'YouTube', cast: 'playing'), mando), isNull);
    });

    test('encender la tele nunca pasa por el Chromecast', () async {
      final ordenes = <http.Request>[];
      final h = casa('off', null, ordenes: ordenes);
      await h.service('media_player', 'turn_on', {'entity_id': 'media_player.sony_kd_43xh8596'});
      await h.toggle(h.entities['media_player.sony_kd_43xh8596']!);
      await h.toggle(h.entities['media_player.sony_kd_43xh8596_2']!);
      await TeleViva.poner(h, mando, true);
      final envios = ordenes.where((r) => r.method == 'POST').toList();
      expect(envios.length, 4);
      for (final r in envios) {
        expect(r.url.path, startsWith('/api/services/remote/'));
        expect(r.body, contains(mando));
      }
      expect(TeleViva.encendida(h.entities[mando]!), isTrue, reason: 'se enseña encendida mientras arranca');
      h.dispose();
    });
  });

  testWidgets('se pasa de habitación deslizando, se baja por la lista y se toca en la imagen', (t) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(824, 1600);
    addTearDown(t.view.reset);
    final c = (await t.runAsync(() => _casa('dani')))!;
    await t.runAsync(() async {
      for (final e in Viviendas.i.para(c)!.estancias) {
        await Capas.i.pedir(e);
        await Capas.i.pedir(e, mini: true);
      }
    });
    await t.pumpWidget(MaterialApp(
      theme: aureTheme(),
      home: Material(child: PageView(children: [HomeTab(home: c, alVerHabitaciones: () {}), const SizedBox()])),
    ));
    await t.pump(const Duration(seconds: 1));
    await t.tapAt(t.getCenter(find.byType(PuntoTocable).first));
    await t.pump(const Duration(seconds: 1));
    expect(c.entities['light.luz_dormitorio']!.isOn, isFalse);
    await t.dragFrom(const Offset(350, 220), const Offset(-280, 0));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(estanciaVista.value, 'pasillo');
    await t.flingFrom(const Offset(350, 220), const Offset(-150, 0), 1500);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(estanciaVista.value, 'bano');
    final antes = t.getTopLeft(find.text('Tu día')).dy;
    await t.dragFrom(const Offset(200, 700), const Offset(0, -400));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.getTopLeft(find.text('Tu día')).dy, lessThan(antes - 200));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
    c.dispose();
  }, skip: !_hayDani);

  group('capturas', () {
    const movil = Size(412, 915), pared = Size(1280, 800), chico = Size(360, 640), vertical = Size(800, 1280);
    testWidgets('móvil', (t) async {
      final c = (await t.runAsync(() => _casa('dani')))!;
      final e = Viviendas.i.para(c)!.estancias;
      c.entities['sun.sun'] = const HaEntity('sun.sun', 'below_horizon', {'elevation': -20});
      await _foto(t, 'm1_salon', movil, HomeTab(home: c, alVerHabitaciones: () {}), pedir: e);
      c.entities['light.innr_rb_282_c'] = const HaEntity('light.innr_rb_282_c', 'on', {
        'friendly_name': 'Luz del pasillo', 'brightness': 200, 'color_mode': 'hs', 'hs_color': [220.0, 92.0], 'rgb_color': [20, 93, 255],
        'supported_color_modes': ['hs', 'color_temp'],
      });
      estanciaVista.value = 'pasillo';
      await _foto(t, 'm2_pasillo', movil, HomeTab(home: c, alVerHabitaciones: () {}), pedir: e);
      c.entities['switch.dormitorio_cargador'] = const HaEntity('switch.dormitorio_cargador', 'on', {'friendly_name': 'Aire caliente'});
      estanciaVista.value = 'bano';
      await _foto(t, 'm3_bano', movil, HomeTab(home: c, alVerHabitaciones: () {}), pedir: e);
      await _foto(t, 'm4_chico', chico, HomeTab(home: c, alVerHabitaciones: () {}), pedir: e);
      await _foto(t, 'm5_habitaciones', movil, RoomsTab(home: c), pedir: e);
      await _foto(t, 'm6_escenas', movil, ScenesTab(home: c));
      c.entities['sun.sun'] = const HaEntity('sun.sun', 'above_horizon', {'elevation': 28});
      estanciaVista.value = 'salon';
      I18n.i.idioma = Idioma.ar;
      await _foto(t, 'm7_arabe', movil, HomeTab(home: c, alVerHabitaciones: () {}), pedir: e);
      c.dispose();
    }, skip: !_hayDani);
    testWidgets('lo que hay en la tele', (t) async {
      final c = (await t.runAsync(() => _casa('dani')))!;
      final e = Viviendas.i.para(c)!.estancias;
      for (final (n, app) in const [('spotify', 'Spotify'), ('netflix', 'com.netflix.ninja'), ('youtube', 'YouTube'), ('max', 'com.wbd.stream'), ('movistar', 'es.plus.yomvi'), ('dazn', 'com.dazn'), ('mitele', 'tv.accedo.mitele_xdk'), ('prime', 'com.amazon.amazonvideo.livingroom'), ('disney', 'com.disney.disneyplus'), ('atres', 'com.atresmedia.atresplayer'), ('sky', 'com.skyshowtime.skyshowtime'), ('pluto', 'tv.pluto.android'), ('directo', 'com.sony.dtv.tvx'), ('inicio', 'com.google.android.tvlauncher')]) {
        c.entities['remote.sony_kd_43xh8596'] = HaEntity('remote.sony_kd_43xh8596', 'on', {'friendly_name': 'Tele', 'current_activity': app});
        await _foto(t, 'v_$n', movil, HomeTab(home: c, alVerHabitaciones: () {}), pedir: e);
      }
      c.entities['remote.sony_kd_43xh8596'] = const HaEntity('remote.sony_kd_43xh8596', 'on', {'friendly_name': 'Tele', 'current_activity': 'Spotify'});
      await _foto(t, 'v_mando', movil, MandoTele(home: c));
      final v = (await t.runAsync(() => _casa('villa')))!;
      v.entities['remote.villa_cine'] = const HaEntity('remote.villa_cine', 'on', {'friendly_name': 'Pantalla', 'current_activity': 'com.netflix.ninja'});
      estanciaVista.value = 'cine';
      await _foto(t, 'v_villa', movil, HomeTab(home: v, alVerHabitaciones: () {}), pedir: [Viviendas.i.para(v)!.estancias.firstWhere((x) => x.id == 'cine')]);
      c.dispose();
      v.dispose();
    }, skip: !_hayDani);
    testWidgets('inicio entero', (t) async {
      final c = (await t.runAsync(() => _casa('dani')))!;
      await _foto(t, 'm8_entero', const Size(412, 2300), HomeTab(home: c, alVerHabitaciones: () {}), escala: 1, pedir: Viviendas.i.para(c)!.estancias);
      c.dispose();
    }, skip: !_hayDani);
    testWidgets('pared', (t) async {
      final c = (await t.runAsync(() => _casa('dani')))!;
      final e = Viviendas.i.para(c)!.estancias;
      c.entities['sun.sun'] = const HaEntity('sun.sun', 'above_horizon', {'elevation': 30});
      Widget panel(CasaDeMuestra x) => Row(children: [
            Expanded(flex: 7, child: HousePanel(home: x, alAjustes: () {})),
            Expanded(
              flex: 6,
              child: ValueListenableBuilder<String?>(
                valueListenable: estanciaVista,
                builder: (_, v, __) {
                  final viv = Viviendas.i.para(x)!;
                  return PanelEstancia(home: x, vivienda: viv, estancia: viv.estancias.firstWhere((e) => e.id == v, orElse: () => viv.estancias.first));
                },
              ),
            ),
          ]);
      await _foto(t, 't1_salon', pared, panel(c), escala: 1, pedir: e);
      await _foto(t, 't4_habitaciones', const Size(700, 800), RoomsTab(home: c), escala: 1, pedir: e);
      await _foto(t, 't2_vertical', vertical, HomeTab(home: c, alVerHabitaciones: () {}), escala: 1, pedir: e);
      final v = (await t.runAsync(() => _casa('villa')))!;
      await _foto(t, 't3_villa', pared, panel(v), escala: 1, pedir: Viviendas.i.para(v)!.estancias.take(2).toList());
      await _foto(t, 'm9_villa', movil, HomeTab(home: v, alVerHabitaciones: () {}), pedir: Viviendas.i.para(v)!.estancias.take(2).toList());
      PantallaStore.i.relojSeda = true;
      await _foto(t, 'r1_seda', pared, AmbientScreen(home: c, alDespertar: () {}), escala: 1);
      await _foto(t, 'r2_seda_movil', movil, AmbientScreen(home: c, alDespertar: () {}));
      c.dispose();
      v.dispose();
    }, skip: !_hayDani);
    testWidgets('villa', (t) async {
      final c = (await t.runAsync(() => _casa('villa')))!;
      final v = Viviendas.i.para(c)!;
      Estancia de(String id) => v.estancias.firstWhere((e) => e.id == id);
      void hora(int altura) => c.entities['sun.sun'] = HaEntity('sun.sun', altura > 0 ? 'above_horizon' : 'below_horizon', {'elevation': altura});
      Widget inicio() => HomeTab(home: c, alVerHabitaciones: () {});
      hora(-20);
      for (final e in v.estancias) {
        estanciaVista.value = e.id;
        await _foto(t, 'x_${e.id}', movil, inicio(), pedir: [e]);
      }
      // De día, con las cortinas abiertas, a medias y cerradas.
      hora(32);
      for (final id in const ['piscina', 'salon', 'suite', 'fachada', 'azotea']) {
        estanciaVista.value = id;
        await _foto(t, 'y_$id', movil, inicio(), pedir: [de(id)]);
      }
      estanciaVista.value = 'salon';
      await t.runAsync(() async { await c.service('cover', 'set_cover_position', {'entity_id': 'cover.villa_salon', 'position': 45}); await Future<void>.delayed(const Duration(seconds: 5)); });
      await _foto(t, 'z_salon_medias', movil, inicio(), pedir: [de('salon')]);
      await t.runAsync(() async { await c.service('cover', 'close_cover', {'entity_id': 'cover.villa_salon'}); await Future<void>.delayed(const Duration(seconds: 5)); });
      await _foto(t, 'z_salon_cerrado', movil, inicio(), pedir: [de('salon')]);
      await t.runAsync(() async { await c.service('cover', 'open_cover', {'entity_id': 'cover.villa_garaje'}); await Future<void>.delayed(const Duration(seconds: 5)); });
      await t.runAsync(() async { await c.service('cover', 'open_cover', {'entity_id': 'cover.villa_porton'}); await Future<void>.delayed(const Duration(seconds: 5)); });
      for (final id in const ['garaje', 'fachada']) {
        estanciaVista.value = id;
        await _foto(t, 'z_${id}_abierto', movil, inicio(), pedir: [de(id)]);
      }
      hora(-20);
      await _foto(t, 'w_habitaciones', const Size(412, 1900), RoomsTab(home: c), escala: 1.5);
      await _foto(t, 'w_camaras', movil, CamarasScreen(home: c));
      estanciaVista.value = 'salon';
      await _foto(t, 'w_entero', const Size(412, 2700), inicio(), escala: 1.4, pedir: [de('salon')]);
      await _foto(t, 'w_chico', chico, inicio(), pedir: [de('salon')]);
      Widget hoja(void Function(BuildContext) abrir) {
        var hecho = false;
        return Builder(builder: (x) {
          if (!hecho) WidgetsBinding.instance.addPostFrameCallback((_) => abrir(x));
          hecho = true;
          return const SizedBox.expand();
        });
      }

      await _foto(t, 'w_plano', movil, hoja((x) => abrirCasa(x, c, v)));
      await _foto(t, 'w_plano_sotano', movil, hoja((x) => abrirCasa(x, c, v)), toca: ['Sótano']);
      await _foto(t, 'w_plano_chico', chico, hoja((x) => abrirCasa(x, c, v)));
      await _foto(t, 'w_buscar', movil, hoja((x) => abrirCasa(x, c, v, buscando: true)));
      await _foto(t, 'w_luces', movil, hoja((x) => abrirLuces(x, c, de('salon'))));
      await _foto(t, 'w_luces_una', movil, hoja((x) => abrirLuces(x, c, de('salon'))), toca: ['Lámpara']);
      await _foto(t, 'f_cortinas', movil, inicio(), pedir: [de('salon')], toca: ['Cortinas']);
      await _foto(t, 'f_tele', movil, inicio(), pedir: [de('salon')], toca: ['Tele']);
      await _foto(t, 'f_color', movil, inicio(), pedir: [de('salon')], toca: ['Color']);
      await _foto(t, 'f_suave', movil, inicio(), pedir: [de('salon')], toca: ['Suave']);
      await _foto(t, 'f_todo', movil, inicio(), pedir: [de('salon')], toca: ['Todo']);
      estanciaVista.value = 'piscina';
      await _foto(t, 'f_agua', movil, inicio(), pedir: [de('piscina')], toca: ['Agua']);
      await _foto(t, 'f_camaras', movil, inicio(), pedir: [de('piscina')], toca: ['Cámaras']);
      estanciaVista.value = 'fachada';
      await _foto(t, 'f_puerta', movil, inicio(), pedir: [de('fachada')], toca: ['Puerta']);
      estanciaVista.value = 'salon';
      await _foto(t, 'w_deshacer', movil, RoomsTab(home: c), toca: ['Apagar todas']);
      await _foto(t, 'w_tablet', pared, Row(children: [
        Expanded(flex: 7, child: HousePanel(home: c, alAjustes: () {})),
        Expanded(flex: 6, child: PanelEstancia(home: c, vivienda: v, estancia: de('salon'))),
      ]), escala: 1, pedir: [de('salon')]);
      I18n.i.idioma = Idioma.ar;
      await t.pump(const Duration(seconds: 60));
      final ar = (await t.runAsync(() => _casa('villa')))!;
      await _foto(t, 'w_arabe', movil, HomeTab(home: ar, alVerHabitaciones: () {}), pedir: [de('salon')]);
      await t.pump(const Duration(seconds: 60));
      ar.dispose();
      c.dispose();
    }, timeout: const Timeout(Duration(minutes: 20)));
    testWidgets('entrada', (t) async {
      await _foto(t, 'e1_conectar', movil, ConnectScreen(alConectar: (_) async => null, urlInicial: 'http://homeassistant.local', alMuestra: (_) {}));
    });
  });
}
