import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'seguridad/politica_conexion.dart';
import 'sesion.dart';
import 'notificacion_evento.dart';

/// Filtra las direcciones persistidas antes de que el vigía renueve un token o
/// abra un WebSocket. Se expone para poder probar la frontera de seguridad sin
/// arrancar un servicio Android.
@visibleForTesting
List<String>? direccionesVigiaSeguras(String? casa, String? fuera) {
  if (casa == null || casa.trim().isEmpty) return null;
  final seguras = PoliticaConexion.direccionesSeguras(casa, fuera ?? '');
  if (seguras == null) return null;
  return seguras.map((d) => d.replaceAll(RegExp(r'/+$'), '')).toList();
}

/// Con la app visible el vigía cede el aviso a la interfaz. Si ambos isolates
/// coinciden durante una transición, usan el mismo ID determinista y Android
/// reemplaza la notificación en vez de duplicarla.
@visibleForTesting
bool vigiaDebeNotificarSistema(String tipo, {required bool appVisible}) =>
    !appVisible;

/// Avisos con la app cerrada.
///
/// Un servicio de Android en segundo plano mantiene abierta una conexión ligera con la casa
/// (la misma de la app, sin servidores de terceros) y convierte en notificaciones los avisos
/// importantes: alarma, agua, humo, puertas, piscina, permisos y pedidos. Android obliga a
/// mostrar una notificación fija discreta mientras el servicio está activo.
class FondoAvisos {
  FondoAvisos._();

  static const _almacen = FlutterSecureStorage();
  static const _canalFijo = 'aure_vigilancia';
  static const canalAvisos = 'aure_avisos_casa';
  static const canalCriticos = 'aure_avisos_criticos';

  static bool get _soportado => !kIsWeb && Platform.isAndroid;

  /// ¿Está activado? Por defecto sí: es lo que espera alguien que tiene alarma o sensores de agua.
  static Future<bool> activado() async => (await _almacen.read(key: 'avisos_fondo')) != '0';

  static Future<void> cambiar(bool valor) async {
    await _almacen.write(key: 'avisos_fondo', value: valor ? '1' : '0');
    if (valor) {
      await iniciar();
    } else {
      await parar();
    }
  }

  /// Se llama al arrancar la app (con la casa ya conectada).
  static Future<void> iniciar() async {
    if (!_soportado || !await activado()) return;
    try {
      final notis = FlutterLocalNotificationsPlugin();
      final android = notis.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(const AndroidNotificationChannel(
        _canalFijo,
        'Auré vigilando',
        description: 'Notificación fija mientras Auré está atento a los avisos de la casa.',
        importance: Importance.min,
        showBadge: false,
      ));
      await android?.createNotificationChannel(const AndroidNotificationChannel(
        canalAvisos,
        'Avisos de la casa',
        description: 'Puertas abiertas, piscina, riego, pedidos y permisos.',
        importance: Importance.high,
      ));
      await android?.createNotificationChannel(const AndroidNotificationChannel(
        canalCriticos,
        'Alarmas de la casa',
        description: 'Alarma, agua, humo o gas.',
        importance: Importance.max,
      ));
      final servicio = FlutterBackgroundService();
      await servicio.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: _alArrancar,
          autoStart: true,
          autoStartOnBoot: true,
          isForegroundMode: true,
          notificationChannelId: _canalFijo,
          initialNotificationTitle: 'Auré',
          initialNotificationContent: 'Atenta a los avisos de tu casa',
          foregroundServiceNotificationId: 7311,
        ),
        iosConfiguration: IosConfiguration(autoStart: false, onForeground: _alArrancar),
      );
      if (!await servicio.isRunning()) await servicio.startService();
    } catch (_) {
      // Si este móvil no deja servicios en segundo plano, la app sigue avisando estando abierta.
    }
  }

  static Future<void> parar() async {
    if (!_soportado) return;
    try {
      FlutterBackgroundService().invoke('parar');
    } catch (_) {}
  }

  /// La app avisa de si está a la vista: si lo está, los avisos los enseña ella y el servicio calla.
  static void visible(bool siOno) {
    if (!_soportado) return;
    try {
      FlutterBackgroundService().invoke('visible', {'visible': siOno});
    } catch (_) {}
  }

  /// La casa ha cambiado (otra dirección o sesión): el servicio se vuelve a conectar.
  static void reconectar() {
    if (!_soportado) return;
    try {
      FlutterBackgroundService().invoke('reconectar');
    } catch (_) {}
  }
}

// ----------------------------------------------------------------------------------------
// Lo que corre en segundo plano (otro "isolate", sin acceso a la interfaz).
// ----------------------------------------------------------------------------------------

@pragma('vm:entry-point')
Future<void> _alArrancar(ServiceInstance servicio) async {
  DartPluginRegistrant.ensureInitialized();
  WidgetsFlutterBinding.ensureInitialized();
  final vigia = _Vigia(servicio);
  servicio.on('parar').listen((_) {
    vigia.cerrar();
    servicio.stopSelf();
  });
  servicio.on('visible').listen((d) => vigia.appVisible = d?['visible'] == true);
  servicio.on('reconectar').listen((_) => vigia.reconectar());
  await vigia.empezar();
}

class _Vigia {
  _Vigia(this.servicio);

  final ServiceInstance servicio;
  final _notis = FlutterLocalNotificationsPlugin();
  static const _almacen = FlutterSecureStorage();

  bool appVisible = false;
  bool _cerrado = false;
  WebSocket? _ws;
  int _id = 1;
  int _espera = 5;
  int _notiId = 100;
  Timer? _latido;

  static const _eventos = ['aure_aviso', 'aure_permiso_solicitado', 'aure_pedido'];

  Future<void> empezar() async {
    try {
      await _notis.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      );
    } catch (_) {}
    unawaited(_bucle());
  }

  void cerrar() {
    _cerrado = true;
    _latido?.cancel();
    _ws?.close();
  }

  void reconectar() {
    _espera = 1;
    _ws?.close();
  }

  Future<void> _bucle() async {
    while (!_cerrado) {
      try {
        await _conectar();
        _espera = 5;
      } catch (_) {}
      if (_cerrado) break;
      await Future<void>.delayed(Duration(seconds: _espera));
      _espera = (_espera * 2).clamp(5, 300).toInt();
    }
  }

  /// Direcciones de la casa (primero la de casa, luego la de fuera) y un token válido.
  Future<(List<String>, String)?> _credenciales() async {
    final casa = await _almacen.read(key: 'url');
    final fuera = await _almacen.read(key: 'url_fuera');
    final direcciones = direccionesVigiaSeguras(casa, fuera);
    if (direcciones == null || direcciones.isEmpty) return null;
    var token = await _almacen.read(key: 'token');
    final renovacion = await _almacen.read(key: 'refresh_token');
    if (renovacion != null && renovacion.isNotEmpty) {
      for (final d in direcciones) {
        final nuevo = await Sesion.renovar(d, renovacion);
        if (nuevo != null) {
          token = nuevo;
          break;
        }
      }
    }
    if (token == null || token.isEmpty) return null;
    return (direcciones, token);
  }

  Future<void> _conectar() async {
    final cred = await _credenciales();
    if (cred == null) {
      await Future<void>.delayed(const Duration(minutes: 1));
      return;
    }
    final (direcciones, token) = cred;
    WebSocket? ws;
    for (final d in direcciones) {
      final url = '${d.replaceFirst(RegExp(r'^http'), 'ws')}/api/websocket';
      try {
        ws = await WebSocket.connect(url).timeout(const Duration(seconds: 8));
        break;
      } catch (_) {}
    }
    if (ws == null) return;
    _ws = ws;
    final terminado = Completer<void>();
    ws.listen(
      (mensaje) => _recibir(ws!, token, mensaje),
      onDone: () {
        if (!terminado.isCompleted) terminado.complete();
      },
      onError: (_) {
        if (!terminado.isCompleted) terminado.complete();
      },
      cancelOnError: true,
    );
    _latido?.cancel();
    _latido = Timer.periodic(const Duration(seconds: 50), (_) {
      try {
        ws?.add(jsonEncode({'id': _id++, 'type': 'ping'}));
      } catch (_) {}
    });
    await terminado.future;
    _latido?.cancel();
  }

  void _recibir(WebSocket ws, String token, dynamic mensaje) {
    final m = jsonDecode(mensaje as String) as Map<String, dynamic>;
    switch (m['type']) {
      case 'auth_required':
        ws.add(jsonEncode({'type': 'auth', 'access_token': token}));
      case 'auth_ok':
        for (final e in _eventos) {
          ws.add(jsonEncode({'id': _id++, 'type': 'subscribe_events', 'event_type': e}));
        }
      case 'auth_invalid':
        ws.close();
      case 'event':
        final ev = m['event'];
        if (ev is Map) _evento(ev['event_type']?.toString() ?? '', Map<String, dynamic>.from(ev['data'] as Map? ?? {}));
    }
  }

  Future<void> _evento(String tipo, Map<String, dynamic> d) async {
    if (!vigiaDebeNotificarSistema(tipo, appVisible: appVisible)) return;
    String titulo;
    String texto;
    int? notificationId;
    var critico = false;
    switch (tipo) {
      case 'aure_aviso':
        texto = (d['texto'] ?? '').toString();
        if (texto.trim().isEmpty) return;
        titulo = (d['titulo'] ?? 'Auré').toString();
        final grupo = (d['grupo'] ?? '').toString();
        notificationId = idNotificacionAureAviso(
          titulo,
          texto,
          grupo: grupo,
        );
        critico = d['prioridad'] == 'critica';
      case 'aure_permiso_solicitado':
        titulo = 'Auré necesita tu permiso';
        texto = (d['titulo'] ?? d['descripcion'] ?? 'Abre la app para confirmar o cancelar.').toString();
      case 'aure_pedido':
        final estado = (d['estado'] ?? '').toString();
        if (estado.isEmpty) return;
        titulo = (d['titulo'] ?? 'Tu pedido').toString();
        texto = estado;
      default:
        return;
    }
    try {
      await _notis.show(
        id: notificationId ?? _notiId++,
        title: titulo,
        body: texto,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            critico ? FondoAvisos.canalCriticos : FondoAvisos.canalAvisos,
            critico ? 'Alarmas de la casa' : 'Avisos de la casa',
            importance: critico ? Importance.max : Importance.high,
            priority: critico ? Priority.max : Priority.high,
            category: critico ? AndroidNotificationCategory.alarm : AndroidNotificationCategory.status,
            fullScreenIntent: critico,
            styleInformation: BigTextStyleInformation(texto),
          ),
        ),
      );
    } catch (_) {}
  }
}
