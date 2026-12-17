import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../costumbres.dart';
import '../home_admin.dart';
import '../i18n.dart';
import '../seguridad/politica_conexion.dart';
import '../uso.dart';
import '../voz.dart';
import 'agrupacion_televisores.dart';
import 'inventario_fisico.dart';
import 'trazabilidad.dart';

/// Un aparato de la casa (luz, persiana, clima...).
class HaEntity {
  const HaEntity(this.id, this.state, this.attributes);

  final String id;
  final String state;
  final Map<String, dynamic> attributes;

  String get domain => id.split('.').first;
  String get name => (attributes['friendly_name'] as String?) ?? id;
  bool get isOn => state == 'on';

  /// Brillo de 0 a 1 (solo luces encendidas).
  double get brightness {
    if (!isOn) return 0;
    final b = attributes['brightness'];
    if (b is num) return (b / 255).clamp(0.0, 1.0).toDouble();
    return 1;
  }

  /// Color de la luz, si lo tiene.
  Color? get rgb {
    final c = attributes['rgb_color'];
    if (c is List && c.length >= 3) {
      return Color.fromARGB(255, (c[0] as num).toInt(), (c[1] as num).toInt(),
          (c[2] as num).toInt());
    }
    return null;
  }

  HaEntity withState(String newState) => HaEntity(id, newState, attributes);
}

class HaArea {
  const HaArea(this.id, this.name);

  final String id;
  final String name;
}

enum HaStatus { connecting, connected, error }

/// Un evento de la agenda de hoy.
class Evento {
  const Evento(this.titulo, this.inicio, this.todoElDia);

  final String titulo;
  final DateTime inicio;
  final bool todoElDia;
}

/// Una persona de la casa (según Home Assistant).
class Persona {
  const Persona(this.id, this.nombre);

  final String id;
  final String nombre;
}

/// Toda la casa: estado en tiempo real, habitaciones y acciones.
class HaHome extends ChangeNotifier {
  /// [direcciones]: primero la de casa y después la de fuera (si hay). Auré usa sola la que responda.
  /// [renovar]: si la sesión es con usuario y contraseña, pide un token nuevo cuando caduca.
  HaHome(
    List<String> direcciones,
    this.token, {
    this.renovar,
  })  : _direcciones = List<String>.of(direcciones),
        baseUrl = direcciones.isEmpty ? '' : direcciones.first,
        _guest = false,
        guestExpiresAt = null,
        guestScopes = const [],
        _http = http.Client();

  HaHome.guest(
    Uri issuer,
    this.token, {
    required DateTime expiresAt,
    required List<String> areas,
    required List<String> scopes,
    http.Client? httpClient,
  })  : _direcciones = [issuer.toString()],
        baseUrl = issuer.toString(),
        renovar = null,
        _guest = true,
        guestExpiresAt = expiresAt,
        guestScopes = List<String>.unmodifiable(scopes),
        _http = httpClient ?? http.Client() {
    soloAreas = areas.toSet();
    esAdmin = false;
  }

  final List<String> _direcciones;
  List<String> get direcciones => List<String>.unmodifiable(_direcciones);
  String baseUrl;
  String token;
  final Future<String?> Function(String base)? renovar;
  final bool _guest;
  bool get esInvitado => _guest;
  DateTime? guestExpiresAt;
  List<String> guestScopes;
  final http.Client _http;

  late final HomeAdminClient homeAdmin = HomeAdminClient(
    baseUrl: () => baseUrl,
    homeAssistantToken: () => token,
  );

  static const controlables = {
    'light',
    'switch',
    'cover',
    'climate',
    'media_player',
    'fan'
  };

  final Map<String, HaEntity> entities = {};
  List<HaArea> areas = [];

  /// Invitados: solo ven y controlan estas estancias (null = todas).
  Set<String>? soloAreas;
  HaStatus status = HaStatus.connecting;
  String? error;

  /// Quien quiera enterarse de eventos personalizados de Home Assistant (permisos, etc.).
  final List<void Function(String tipo, Map<String, dynamic> datos)>
      _oyentesEvento = [];

  void escucharEventos(
          void Function(String tipo, Map<String, dynamic> datos) oyente) =>
      _oyentesEvento.add(oyente);

  void dejarDeEscucharEventos(
          void Function(String tipo, Map<String, dynamic> datos) oyente) =>
      _oyentesEvento.remove(oyente);

  /// Última frase oída por cada estancia (según los puntos de voz del techo).
  final Map<String?, String> fraseOida = {};

  // Quién está conectado
  String? usuarioNombre;
  bool esAdmin = false;

  /// Administrar aparatos y estancias exige propietario, no solo administrador.
  bool esPropietario = false;
  List<Persona> personas = [];

  final Map<String, String> _areaDirecta = {};
  final Map<String, String> _areaDispositivo = {};
  final Map<String, String> _dispositivoDe = {};
  final Map<String, String> _plataformaDe = {};
  final Map<String, List<String>> _aliasesDe = {};
  final Map<String, String> _fabricanteDispositivo = {};
  final Map<String, String> _modeloDispositivo = {};
  List<RegistroDispositivo> _registroDispositivos = const [];
  List<RegistroEntidad> _registroEntidades = const [];
  bool _areasListas = false;
  bool _dispositivosListos = false;
  bool _entidadesListas = false;
  final List<AccionLocal> _acciones = [];
  int _siguienteAccion = 0;

  List<AccionLocal> get accionesRecientes => List.unmodifiable(_acciones);
  AccionLocal? get ultimoFalloAccion {
    for (final accion in _acciones.reversed) {
      if (accion.resultado == ResultadoAccion.rechazada ||
          accion.resultado == ResultadoAccion.sinConfirmacion) {
        return accion;
      }
    }
    return null;
  }

  void descartarFallosAccion() {
    _acciones.removeWhere(
      (a) =>
          a.resultado == ResultadoAccion.rechazada ||
          a.resultado == ResultadoAccion.sinConfirmacion,
    );
    _avisar();
  }

  WebSocket? _ws;
  int _siguienteId = 0;
  final Map<int, void Function(dynamic)> _pendientes = {};
  final Map<int, Completer<dynamic>> _esperas = {};
  final Map<int, Completer<bool?>> _esperasAccion = {};
  Timer? _reintento;
  Timer? _renovacion;
  Timer? _reintentoRevocacion;
  Timer? _guestPolling;
  bool _fueraDeLinea = false;
  bool _cerrado = false;
  String? _conversacionId;

  /// Quién habla desde este móvil (su nombre y su perfil de Netflix), para que la casa lo sepa.
  static String nombreHablante = '';
  static int perfilNetflix = 0;

  /// Asistente preferido (para hablar con él "en directo", frase a frase).
  String? _pipeline;

  /// Respuestas que llegan poco a poco (la IA hablando mientras piensa).
  final Map<int, void Function(Map<String, dynamic>)> _flujos = {};

  /// Lo último que se ha tocado hablando, para entender "súbela", "apágala", "otra vez"…
  List<String> _ultimasEntidades = [];
  String? _ultimaOrden;
  DateTime? _ultimaVez;

  /// Respuesta larga que la IA deja "completa en la app" (plan, comparativa…).
  final detalle = ValueNotifier<Detalle?>(null);

  void _ponerDetalle(String titulo, String texto) {
    if (texto.trim().isEmpty) return;
    detalle.value = Detalle(titulo.trim().isEmpty ? 'Auré' : titulo.trim(),
        texto.trim(), DateTime.now());
  }

  /// Haspeer también puede dejar el detalle como notificación de Home Assistant: se recoge aquí.
  void _suscribirDetalles() {
    final id = ++_siguienteId;
    final vistas = <String>{};
    var primera = true;
    _flujos[id] = (ev) {
      final avisos = ev['notifications'];
      final tipo = ev['type'];
      if (avisos is! Map) return;
      for (final entrada in avisos.entries) {
        final n = entrada.value;
        if (n is! Map) continue;
        final clave = entrada.key.toString();
        if (vistas.contains(clave)) continue;
        vistas.add(clave);
        // Las que ya estaban al conectar no se enseñan como nuevas.
        if (primera || tipo == 'removed') continue;
        final titulo = (n['title'] ?? '').toString();
        final texto = (n['message'] ?? '').toString();
        if (RegExp(r'aur[eé]|haspeer|detalle|completo', caseSensitive: false)
                .hasMatch('$clave $titulo') ||
            texto.length > 400) {
          _ponerDetalle(titulo, texto);
        }
      }
      primera = false;
    };
    _enviar({'id': id, 'type': 'persistent_notification/subscribe'});
  }

  /// La última respuesta fue una orden sencilla ya hecha ("Encendida"): basta con un pitido.
  bool ultimaFueAccion = false;

  /// Petición directa por la conexión abierta (para pantallas como la lista de la compra).
  Future<dynamic> pedirWs(Map<String, dynamic> mensaje,
          {Duration espera = const Duration(seconds: 10)}) =>
      _pedir(mensaje, espera: espera);

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  // ---------- Conexión ----------

  Future<void> start() async {
    if (_guest) {
      await _startGuest();
      return;
    }
    if (!_normalizarDirecciones()) {
      status = HaStatus.error;
      error = t('conectar.direccionInsegura');
      _avisar();
      return;
    }
    await _elegirDireccion();
    if (renovar != null) {
      await _renovarToken();
      // Los tokens de sesión duran 30 minutos: se renuevan antes de que caduquen.
      _renovacion =
          Timer.periodic(const Duration(minutes: 20), (_) => _renovarToken());
    }
    await _cargarEstados();
    await _cargarNombre();
    _abrirSocket();
  }

  Future<void> _startGuest() async {
    final issuer = Uri.tryParse(baseUrl);
    if (issuer == null ||
        issuer.scheme != 'https' ||
        issuer.host.isEmpty ||
        issuer.userInfo.isNotEmpty ||
        issuer.fragment.isNotEmpty ||
        (issuer.path.isNotEmpty && issuer.path != '/') ||
        issuer.hasQuery ||
        !const {443, 8443, 10000}
            .contains(issuer.hasPort ? issuer.port : 443)) {
      _fallo(t('conectar.direccionInsegura'));
      return;
    }
    if (guestExpiresAt != null && !guestExpiresAt!.isAfter(DateTime.now())) {
      _guestCaducado();
      return;
    }
    await _cargarSesionGuest();
    if (status == HaStatus.error) return;
    await _cargarEstadosGuest();
    if (status != HaStatus.error) {
      _guestPolling = Timer.periodic(
          const Duration(seconds: 7), (_) => unawaited(_cargarEstadosGuest()));
    }
  }

  Future<void> _cargarSesionGuest() async {
    try {
      final res = await _http
          .get(Uri.parse('$baseUrl/v1/guest/session'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 401) return _guestCaducado();
      if (res.statusCode != 200)
        return _fallo(t('error.respuesta', {'c': '${res.statusCode}'}));
      final root = jsonDecode(res.body);
      if (root is! Map) return _fallo(t('conectar.fallo'));
      final data = root['session'] is Map ? root['session'] as Map : root;
      final expires = (data['expires_at'] as num?)?.toInt();
      if (expires != null)
        guestExpiresAt =
            DateTime.fromMillisecondsSinceEpoch(expires * 1000, isUtc: true);
      final serverAreas = data['areas'];
      if (serverAreas is List)
        soloAreas = serverAreas.map((e) => e.toString()).toSet();
      final serverScopes = data['scopes'];
      if (serverScopes is List)
        guestScopes =
            serverScopes.map((e) => e.toString()).toList(growable: false);
      if (guestExpiresAt != null && !guestExpiresAt!.isAfter(DateTime.now()))
        _guestCaducado();
    } catch (_) {
      _fallo(t('error.conexion'));
    }
  }

  Future<void> _cargarEstadosGuest() async {
    if (_cerrado ||
        (status == HaStatus.error && error == t('inv.caducadoTuyo'))) return;
    try {
      final res = await _http
          .get(Uri.parse('$baseUrl/v1/guest/entities'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 401) return _guestCaducado();
      if (res.statusCode != 200)
        return _fallo(t('error.respuesta', {'c': '${res.statusCode}'}));
      final root = jsonDecode(res.body);
      if (root is! Map || root['entities'] is! List)
        return _fallo(t('conectar.fallo'));
      final nuevas = <String, HaEntity>{};
      final nombresArea = <String, String>{};
      _areaDirecta.clear();
      for (final raw in root['entities'] as List) {
        if (raw is! Map || raw['entity_id'] is! String) continue;
        final s = Map<String, dynamic>.from(raw);
        final id = s['entity_id'] as String;
        final areaId = s['area_id']?.toString();
        final areaName = s['area_name']?.toString();
        if (areaId != null && areaId.isNotEmpty) {
          _areaDirecta[id] = areaId;
          if (areaName != null && areaName.isNotEmpty)
            nombresArea[areaId] = areaName;
        }
        nuevas[id] = HaEntity(
          id,
          s['state']?.toString() ?? 'unknown',
          Map<String, dynamic>.from((s['attributes'] as Map?) ?? const {}),
        );
      }
      entities
        ..clear()
        ..addAll(nuevas);
      areas = [
        for (final entry in nombresArea.entries) HaArea(entry.key, entry.value)
      ]..sort((a, b) => a.name.compareTo(b.name));
      _areasListas = true;
      _dispositivosListos = true;
      _entidadesListas = true;
      status = HaStatus.connected;
      error = null;
      _avisar();
    } catch (_) {
      if (entities.isEmpty) _fallo(t('error.conexion'));
    }
  }

  void _guestCaducado() {
    _guestPolling?.cancel();
    _fallo(t('inv.caducadoTuyo'));
  }

  /// Nombre de la casa en Home Assistant (Ajustes → Sistema → General).
  String? nombreCasa;

  Future<void> _cargarNombre() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/config'), headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final n =
            (jsonDecode(res.body) as Map<String, dynamic>)['location_name']
                ?.toString();
        if (n != null && n.isNotEmpty) nombreCasa = n;
      }
    } catch (_) {}
  }

  /// Prueba primero la dirección de casa y, si no responde, la de fuera.
  Future<void> _elegirDireccion() async {
    if (!_normalizarDirecciones()) {
      status = HaStatus.error;
      error = t('conectar.direccionInsegura');
      return;
    }
    if (_direcciones.length < 2) {
      baseUrl = _direcciones.first;
      return;
    }
    for (var i = 0; i < _direcciones.length; i++) {
      final url = _direcciones[i];
      try {
        // manifest.json no necesita sesión: así no queda un "acceso no válido" en el registro.
        await http
            .get(Uri.parse('$url/manifest.json'))
            .timeout(Duration(milliseconds: i == 0 ? 2500 : 7000));
        // Cualquier respuesta (aunque sea "sin permiso") significa que la casa está ahí.
        if (baseUrl != url) {
          baseUrl = url;
          _avisar();
        }
        return;
      } catch (_) {
        // No responde: probamos la siguiente.
      }
    }
  }

  /// Dirección de casa o de fuera que se está usando ahora.
  bool get usandoFuera =>
      _direcciones.length > 1 && baseUrl != _direcciones.first;

  bool _normalizarDirecciones() {
    if (_direcciones.isEmpty) return false;
    final seguras = PoliticaConexion.direccionesSeguras(
      _direcciones.first,
      _direcciones.length > 1 ? _direcciones[1] : '',
    );
    if (seguras == null) return false;
    _direcciones
      ..clear()
      ..addAll(seguras);
    if (!_direcciones.contains(baseUrl)) baseUrl = _direcciones.first;
    return true;
  }

  /// Única entrada para cambiar endpoints después de crear la conexión.
  bool actualizarDirecciones(List<String> nuevas) {
    if (nuevas.isEmpty) return false;
    final anteriores = List<String>.of(_direcciones);
    _direcciones
      ..clear()
      ..addAll(nuevas);
    if (!_normalizarDirecciones()) {
      _direcciones
        ..clear()
        ..addAll(anteriores);
      return false;
    }
    if (!_direcciones.contains(baseUrl)) baseUrl = _direcciones.first;
    _fueraDeLinea = true;
    _ws?.close();
    _programarReintento();
    _avisar();
    return true;
  }

  Future<bool> _renovarToken() async {
    final r = renovar;
    if (r == null ||
        !_normalizarDirecciones() ||
        !_direcciones.contains(baseUrl)) return false;
    try {
      final nuevo = await r(baseUrl);
      if (nuevo != null) {
        token = nuevo;
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _cargarEstados({bool reintentado = false}) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/states'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 401) {
        if (!reintentado && await _renovarToken()) {
          await _cargarEstados(reintentado: true);
          return;
        }
        _fallo(t('error.token'));
        return;
      }
      if (res.statusCode != 200) {
        _fallo(t('error.respuesta', {'c': '${res.statusCode}'}));
        return;
      }
      final List<dynamic> data = jsonDecode(res.body);
      for (final s in data) {
        _guardar(Map<String, dynamic>.from(s as Map));
      }
      status = HaStatus.connected;
      error = null;
      _avisar();
    } catch (_) {
      _fallo(t('error.conexion'));
    }
  }

  Future<void> _abrirSocket() async {
    if (_cerrado) return;
    // Si se cortó (por ejemplo, al salir de casa), buscamos otra vez qué dirección responde.
    if (_fueraDeLinea) {
      await _elegirDireccion();
      if (renovar != null) await _renovarToken();
      _fueraDeLinea = false;
    }
    final url = '${baseUrl.replaceFirst(RegExp(r'^http'), 'ws')}/api/websocket';
    try {
      final ws = await WebSocket.connect(url);
      if (_cerrado) {
        ws.close();
        return;
      }
      _ws = ws;
      ws.listen(
        _alRecibir,
        onDone: _programarReintento,
        onError: (_) => _programarReintento(),
        cancelOnError: true,
      );
    } catch (_) {
      _programarReintento();
    }
  }

  void _programarReintento() {
    _ws = null;
    _fueraDeLinea = true;
    for (final c in _esperas.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _esperas.clear();
    for (final c in _esperasAccion.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _esperasAccion.clear();
    if (_cerrado) return;
    _reintento?.cancel();
    _reintento = Timer(const Duration(seconds: 5), _abrirSocket);
  }

  /// Envía un mensaje y espera la respuesta (null si falla o tarda demasiado).
  Future<dynamic> _pedir(Map<String, dynamic> mensaje,
      {Duration espera = const Duration(seconds: 10)}) {
    final ws = _ws;
    if (ws == null) return Future.value(null);
    final id = ++_siguienteId;
    final c = Completer<dynamic>();
    _esperas[id] = c;
    ws.add(jsonEncode({'id': id, ...mensaje}));
    return c.future.timeout(espera, onTimeout: () {
      _esperas.remove(id);
      return null;
    });
  }

  Future<bool?> _pedirAccion(Map<String, dynamic> mensaje,
      {Duration espera = const Duration(seconds: 10)}) {
    final ws = _ws;
    if (ws == null) return Future.value(null);
    final id = ++_siguienteId;
    final c = Completer<bool?>();
    _esperasAccion[id] = c;
    ws.add(jsonEncode({'id': id, ...mensaje}));
    return c.future.timeout(espera, onTimeout: () {
      _esperasAccion.remove(id);
      return null;
    });
  }

  void _enviar(Map<String, dynamic> mensaje,
      [void Function(dynamic)? alResponder]) {
    final ws = _ws;
    if (ws == null) return;
    final id = ++_siguienteId;
    if (alResponder != null) _pendientes[id] = alResponder;
    ws.add(jsonEncode({'id': id, ...mensaje}));
  }

  void _alRecibir(dynamic raw) {
    final msg = jsonDecode(raw as String) as Map<String, dynamic>;
    switch (msg['type']) {
      case 'auth_required':
        _ws?.add(jsonEncode({'type': 'auth', 'access_token': token}));
      case 'auth_invalid':
        if (renovar != null) {
          // Puede que el token haya caducado: lo renovamos y volvemos a entrar.
          _renovarToken().then((ok) {
            if (ok) {
              _ws?.close();
            } else {
              _fallo(t('error.token'));
            }
          });
        } else {
          _fallo(t('error.token'));
        }
      case 'auth_ok':
        _alAutenticar();
        _cargarAgente();
        Future<void>.delayed(const Duration(seconds: 3), _cargarPalabra);
      case 'result':
        final flujoR = _flujos[msg['id']];
        if (flujoR != null) {
          if (msg['success'] != true)
            flujoR({'type': 'error', 'data': msg['error']});
          return;
        }
        final accionPendiente = _esperasAccion.remove(msg['id']);
        if (accionPendiente != null) {
          if (!accionPendiente.isCompleted)
            accionPendiente.complete(msg['success'] == true);
          return;
        }
        final espera = _esperas.remove(msg['id']);
        if (espera != null) {
          if (!espera.isCompleted)
            espera.complete(
                msg['success'] == true ? (msg['result'] ?? true) : null);
          return;
        }
        final cb = _pendientes.remove(msg['id']);
        if (cb != null && msg['success'] == true) cb(msg['result']);
      case 'event':
        final flujo = _flujos[msg['id']];
        if (flujo != null) {
          final ev = msg['event'];
          if (ev is Map) flujo(Map<String, dynamic>.from(ev));
          return;
        }
        final evento = msg['event'];
        if (evento is Map && evento['event_type'] == 'aure_detalle') {
          final d = evento['data'];
          if (d is Map)
            _ponerDetalle(
                (d['titulo'] ?? '').toString(), (d['texto'] ?? '').toString());
        }
        if (evento is Map &&
            (evento['event_type'] as String? ?? '').startsWith('aure_')) {
          final datos =
              Map<String, dynamic>.from((evento['data'] as Map?) ?? {});
          for (final oyente in List.of(_oyentesEvento)) {
            oyente(evento['event_type'] as String, datos);
          }
          return;
        }
        if (evento is Map && evento['event_type'] == 'esphome.stt_text') {
          final datos = evento['data'];
          if (datos is Map && datos['text'] != null) {
            final dispositivo = datos['device_id']?.toString();
            fraseOida[dispositivo == null
                ? null
                : _areaDispositivo[dispositivo]] = datos['text'].toString();
            _avisar();
          }
          return;
        }
        if (evento is Map && evento['event_type'] == 'state_changed') {
          final datos = evento['data'] as Map;
          final nuevo = datos['new_state'];
          if (nuevo == null) {
            entities.remove(datos['entity_id']);
          } else {
            _guardar(Map<String, dynamic>.from(nuevo as Map));
          }
          _avisar();
        }
    }
  }

  void _alAutenticar() {
    status = HaStatus.connected;
    error = null;
    _enviar({'type': 'subscribe_events', 'event_type': 'state_changed'});
    // Los puntos de voz (reSpeaker con ESPHome) envían el texto que han oído.
    _enviar({'type': 'subscribe_events', 'event_type': 'esphome.stt_text'});
    // Solicitudes de permiso (solo las recibe el propietario, que es administrador).
    _enviar(
        {'type': 'subscribe_events', 'event_type': 'aure_permiso_solicitado'});
    _enviar(
        {'type': 'subscribe_events', 'event_type': 'aure_permiso_respuesta'});
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_permiso_auto'});
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_pedido'});
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_detalle'});
    _suscribirDetalles();
    for (final e in const [
      'aure_conectar_servicio',
      'aure_servicio_conectado',
      'aure_servicios',
      'aure_guest_created',
      'aure_guest_listed',
      'aure_guest_revoked',
    ]) {
      _enviar({'type': 'subscribe_events', 'event_type': e});
    }
    // Temporizadores y órdenes programadas ("en 30 minutos…"): Home Assistant avisa al terminar.
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_aviso'});
    _enviar({'type': 'auth/current_user'}, (r) {
      usuarioNombre = r['name'] as String?;
      esAdmin = r['is_admin'] == true;
      esPropietario = r['is_owner'] == true;
      _avisar();
    });
    _enviar({'type': 'person/list'}, (r) {
      final lista = <Persona>[];
      for (final grupo in ['storage', 'config']) {
        final personasGrupo = r[grupo];
        if (personasGrupo is List) {
          for (final p in personasGrupo) {
            lista.add(Persona(p['id'] as String, p['name'] as String));
          }
        }
      }
      personas = lista;
      _avisar();
    });
    _enviar({'type': 'get_states'}, (r) {
      for (final s in r as List) {
        _guardar(Map<String, dynamic>.from(s as Map));
      }
      _avisar();
    });
    _enviar({'type': 'config/area_registry/list'}, (r) {
      areas = [
        for (final a in r as List)
          if (soloAreas == null || soloAreas!.contains(a['area_id']))
            HaArea(a['area_id'] as String, a['name'] as String),
      ];
      _areasListas = true;
      _avisar();
    });
    _enviar({'type': 'config/device_registry/list'}, (r) {
      _areaDispositivo.clear();
      _fabricanteDispositivo.clear();
      _modeloDispositivo.clear();
      final lista = r as List;
      _registroDispositivos = [
        for (final d in lista) RegistroDispositivo.desde(d as Map)
      ];
      for (final d in lista) {
        final id = d['id'] as String;
        final area = d['area_id'];
        if (area != null) _areaDispositivo[id] = area as String;
        final fabricante = d['manufacturer']?.toString();
        final modelo = d['model']?.toString();
        if (fabricante != null && fabricante.isNotEmpty)
          _fabricanteDispositivo[id] = fabricante;
        if (modelo != null && modelo.isNotEmpty)
          _modeloDispositivo[id] = modelo;
      }
      _dispositivosListos = true;
      _avisar();
    });
    _enviar({'type': 'config/entity_registry/list'}, (r) {
      _areaDirecta.clear();
      _dispositivoDe.clear();
      _plataformaDe.clear();
      _aliasesDe.clear();
      final lista = r as List;
      _registroEntidades = [
        for (final e in lista) RegistroEntidad.desde(e as Map)
      ];
      for (final e in lista) {
        final id = e['entity_id'] as String;
        if (e['area_id'] != null) _areaDirecta[id] = e['area_id'] as String;
        if (e['device_id'] != null)
          _dispositivoDe[id] = e['device_id'] as String;
        final plataforma = e['platform']?.toString();
        if (plataforma != null && plataforma.isNotEmpty)
          _plataformaDe[id] = plataforma;
        final aliases = e['aliases'];
        if (aliases is List) {
          _aliasesDe[id] = aliases
              .map((a) => a.toString())
              .where((a) => a.trim().isNotEmpty)
              .toList();
        }
      }
      _entidadesListas = true;
      _avisar();
    });
    _avisar();
  }

  void _guardar(Map<String, dynamic> s) {
    final id = s['entity_id'] as String;
    entities[id] = HaEntity(
      id,
      (s['state'] as String?) ?? 'unknown',
      Map<String, dynamic>.from((s['attributes'] as Map?) ?? const {}),
    );
  }

  void _fallo(String mensaje) {
    status = HaStatus.error;
    error = mensaje;
    _avisar();
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    _reintento?.cancel();
    _renovacion?.cancel();
    _reintentoRevocacion?.cancel();
    _guestPolling?.cancel();
    _ws?.close();
    _http.close();
    homeAdmin.close();
    super.dispose();
  }

  // ---------- Consultas ----------

  String? areaOf(String entityId) =>
      _areaDirecta[entityId] ?? _areaDispositivo[_dispositivoDe[entityId]];

  List<String> aliasesOf(String entityId) =>
      List.unmodifiable(_aliasesDe[entityId] ?? const <String>[]);

  /// Recarga inventario y estancias después de `applied` o `undone`.
  Future<void> refrescarAdministracion() async {
    final resultados = await Future.wait<dynamic>([
      _pedir({'type': 'config/area_registry/list'}),
      _pedir({'type': 'config/device_registry/list'}),
      _pedir({'type': 'config/entity_registry/list'}),
    ]);
    final nuevasAreas = resultados[0];
    if (nuevasAreas is List) {
      areas = [
        for (final a in nuevasAreas)
          if (a is Map && a['area_id'] is String && a['name'] is String)
            HaArea(a['area_id'] as String, a['name'] as String),
      ];
      _areasListas = true;
    }
    final dispositivos = resultados[1];
    if (dispositivos is List) {
      _areaDispositivo.clear();
      _registroDispositivos = [
        for (final d in dispositivos.whereType<Map>())
          RegistroDispositivo.desde(d)
      ];
      for (final d in dispositivos.whereType<Map>()) {
        final id = d['id']?.toString();
        final area = d['area_id']?.toString();
        if (id != null && area != null) _areaDispositivo[id] = area;
      }
      _dispositivosListos = true;
    }
    final entidades = resultados[2];
    if (entidades is List) {
      _areaDirecta.clear();
      _dispositivoDe.clear();
      _aliasesDe.clear();
      _registroEntidades = [
        for (final e in entidades.whereType<Map>()) RegistroEntidad.desde(e)
      ];
      for (final e in entidades.whereType<Map>()) {
        final id = e['entity_id']?.toString();
        if (id == null) continue;
        if (e['area_id'] != null) _areaDirecta[id] = e['area_id'].toString();
        if (e['device_id'] != null)
          _dispositivoDe[id] = e['device_id'].toString();
        final aliases = e['aliases'];
        if (aliases is List)
          _aliasesDe[id] = aliases.map((a) => a.toString()).toList();
      }
      _entidadesListas = true;
    }
    await _cargarEstados();
    _avisar();
  }

  String? areaName(String? areaId) {
    if (areaId == null) return null;
    for (final a in areas) {
      if (a.id == areaId) return a.name;
    }
    return null;
  }

  bool get registrosListos =>
      _areasListas && _dispositivosListos && _entidadesListas;

  Map<String, EstadoInventario> get _estadosInventario => {
        for (final e in entities.values)
          e.id: EstadoInventario.desde(e.id, e.state, e.attributes),
      };

  List<DispositivoFisico> get inventarioFisico {
    final remotos = entities.values
        .where((e) => e.domain == 'remote' && e.state != 'unavailable')
        .toList(growable: false);
    final relacionado =
        relacionTeleUnica(remotos.map((mando) => teleDelMando(mando)?.id));
    return construirInventarioFisico(
      dispositivos: _registroDispositivos,
      entidades: _registroEntidades,
      estados: _estadosInventario,
      relacionTeleSinAreaId: relacionado,
    );
  }

  Map<String, dynamic> diagnosticoSanitizado() => crearDiagnosticoSanitizado(
        inventario: inventarioFisico,
        entidades: {for (final e in _registroEntidades) e.entityId: e},
        estados: _estadosInventario,
        areas: areas.length,
        estadoConexion: switch (status) {
          HaStatus.connecting => EstadoConexionDiagnostico.connecting,
          HaStatus.connected => EstadoConexionDiagnostico.connected,
          HaStatus.error => EstadoConexionDiagnostico.error,
        },
        usandoFuera: usandoFuera,
        registrosListos: registrosListos,
      );

  List<HaEntity> get devices {
    final omitidas = {
      for (final e in _registroEntidades)
        if (e.deshabilitada || e.oculta) e.entityId,
    };
    final lista = entities.values
        .where(
            (e) => controlables.contains(e.domain) && e.state != 'unavailable')
        .where((e) => !omitidas.contains(e.id))
        .where((e) => soloAreas == null || soloAreas!.contains(areaOf(e.id)))
        .toList();
    lista.sort((a, b) => a.name.compareTo(b.name));
    return lista;
  }

  /// Aparatos preparados para mostrarse: conserva el inventario real para
  /// escenas/automatizaciones y solo agrupa los endpoints de TV en la interfaz.
  List<HaEntity> get devicesVisibles {
    final controlablesVisibles = devices;
    final media =
        controlablesVisibles.where((e) => e.domain == 'media_player').toList();
    final remotosActivos = entities.values
        .where((e) => e.domain == 'remote' && e.state != 'unavailable')
        .where((e) => soloAreas == null || soloAreas!.contains(areaOf(e.id)))
        .toList();
    final anclaSinAreaId = relacionTeleUnica(
        remotosActivos.map((mando) => teleDelMando(mando)?.id));
    final gruposTele = agruparTelevisores(
      media.map((e) {
        final dispositivo = _dispositivoDe[e.id];
        return EndpointTele(
          entityId: e.id,
          nombre: e.name,
          dispositivoId: dispositivo,
          areaId: areaOf(e.id),
          plataforma: _plataformaDe[e.id],
          claseDispositivo: e.attributes['device_class']?.toString(),
          fabricante:
              dispositivo == null ? null : _fabricanteDispositivo[dispositivo],
          modelo: dispositivo == null ? null : _modeloDispositivo[dispositivo],
          estado: e.state,
        );
      }),
      // Uno o varios mandos sirven de relación solo si todos apuntan de forma
      // inequívoca al mismo reproductor. Dos teles distintas nunca se mezclan.
      relacionSinAreaId: anclaSinAreaId,
    );
    final idsAgrupados = <String>{
      for (final grupo in gruposTele)
        for (final endpoint in grupo.endpoints) endpoint.entityId,
    };
    final lista = [
      for (final e in controlablesVisibles)
        if (!idsAgrupados.contains(e.id)) e,
      for (final grupo in gruposTele) _entidadTeleAgrupada(grupo),
    ];
    lista.sort((a, b) => a.name.compareTo(b.name));
    return lista;
  }

  HaEntity _entidadTeleAgrupada(GrupoTele grupo) {
    final principal = entities[grupo.principal.entityId]!;
    final idEstable = grupo.endpoints.map((e) => e.entityId).toList()..sort();
    return HaEntity(
      idEstable.first,
      principal.state,
      {
        ...principal.attributes,
        'friendly_name': grupo.nombre,
        'device_class': 'tv',
        'aure_tv_agrupada': true,
        'aure_objetivo_media': principal.id,
        'aure_endpoints_media':
            grupo.endpoints.map((e) => e.entityId).toList(growable: false),
      },
    );
  }

  List<HaEntity> inArea(String? areaId) =>
      devices.where((e) => areaOf(e.id) == areaId).toList();

  List<HaEntity> inAreaVisible(String? areaId) =>
      devicesVisibles.where((e) => areaOf(e.id) == areaId).toList();

  /// Puntos de voz de una estancia (satélites de voz de Home Assistant).
  List<HaEntity> satelitesEn(String? areaId) => entities.values
      .where((e) =>
          e.domain == 'assist_satellite' &&
          (areaId == null || areaOf(e.id) == areaId))
      .toList();

  /// Palabras de activación de un punto de voz: (disponibles como (id, nombre), activas, máximo).
  Future<(List<(String, String)>, List<String>, int)?> palabrasActivacion(
      String satelite) async {
    final r = await _pedir(
        {'type': 'assist_satellite/get_configuration', 'entity_id': satelite});
    if (r is! Map) return null;
    final disponibles = <(String, String)>[
      for (final w in (r['available_wake_words'] as List? ?? const []))
        if (w is Map && w['id'] != null)
          (w['id'].toString(), (w['wake_word'] ?? w['id']).toString()),
    ];
    final activas = [
      for (final w in (r['active_wake_words'] as List? ?? const []))
        w.toString()
    ];
    final maximo = (r['max_active_wake_words'] as num?)?.toInt() ?? 1;
    return (disponibles, activas, maximo);
  }

  /// Cambia la palabra de activación de un punto de voz.
  Future<bool> ponerPalabraActivacion(String satelite, String palabra) async {
    final r = await _pedir({
      'type': 'assist_satellite/set_wake_words',
      'entity_id': satelite,
      'wake_word_ids': [palabra],
    });
    if (r != null) await _cargarPalabra();
    return r != null;
  }

  /// Estado de voz de una estancia: idle, listening, processing o responding.
  String estadoVoz(String? areaId) {
    const prioridad = ['listening', 'processing', 'responding'];
    var mejor = 'idle';
    for (final e in satelitesEn(areaId)) {
      if (prioridad.indexOf(e.state) > prioridad.indexOf(mejor))
        mejor = e.state;
    }
    return mejor;
  }

  List<HaEntity> get lights =>
      devices.where((e) => e.domain == 'light').toList();

  List<HaEntity> get scenes =>
      entities.values.where((e) => e.domain == 'scene').toList();

  int get lightsOn => lights.where((e) => e.isOn).length;

  int get playing => devices
      .where((e) => e.domain == 'media_player' && e.state == 'playing')
      .length;

  double? get insideTemp {
    for (final e in devices) {
      final temp = e.attributes['current_temperature'];
      if (e.domain == 'climate' && temp is num) return temp.toDouble();
    }
    return null;
  }

  HaEntity? get tiempo {
    for (final e in entities.values) {
      if (e.domain == 'weather') return e;
    }
    return null;
  }

  int get persianasAbiertas =>
      devices.where((e) => e.domain == 'cover' && e.state == 'open').length;

  /// Eventos de hoy de todos los calendarios de la casa.
  Future<List<Evento>> eventosHoy() async {
    final ahora = DateTime.now();
    final inicio = DateTime(ahora.year, ahora.month, ahora.day);
    final fin = inicio.add(const Duration(days: 1));
    final eventos = <Evento>[];
    for (final id in entities.keys.where((k) => k.startsWith('calendar.'))) {
      try {
        final uri =
            Uri.parse('$baseUrl/api/calendars/$id').replace(queryParameters: {
          'start': inicio.toUtc().toIso8601String(),
          'end': fin.toUtc().toIso8601String(),
        });
        final res = await http
            .get(uri, headers: _headers)
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) continue;
        for (final ev in jsonDecode(res.body) as List) {
          final empieza = ev['start'] as Map;
          final fecha = empieza['dateTime'] ?? empieza['date'];
          final cuando = DateTime.tryParse(fecha.toString());
          if (cuando == null) continue;
          eventos.add(Evento(
            (ev['summary'] ?? '').toString(),
            cuando.toLocal(),
            empieza['dateTime'] == null,
          ));
        }
      } catch (_) {
        // Si un calendario falla, seguimos con los demás.
      }
    }
    eventos.sort((a, b) => a.inicio.compareTo(b.inicio));
    return eventos;
  }

  List<String> idsOf(String domain, [bool Function(HaEntity)? filtro]) {
    return [
      for (final e in devices)
        if (e.domain == domain && (filtro == null || filtro(e))) e.id,
    ];
  }

  // ---------- Acciones ----------

  int _iniciarAccion(String dominio, String servicio, dynamic objetivo) {
    final accion = AccionLocal(
      id: ++_siguienteAccion,
      fecha: DateTime.now(),
      dominio: dominio,
      servicio: servicio,
      entidadId: entidadPrincipal(objetivo),
      resultado: ResultadoAccion.pendiente,
    );
    _acciones.add(accion);
    if (_acciones.length > 30) {
      final terminado =
          _acciones.indexWhere((a) => a.resultado != ResultadoAccion.pendiente);
      if (terminado >= 0) _acciones.removeAt(terminado);
    }
    return accion.id;
  }

  void _terminarAccion(int id, ResultadoAccion resultado, {int? codigo}) {
    final indice = _acciones.indexWhere((a) => a.id == id);
    if (indice < 0) return;
    final terminada =
        _acciones[indice].copiar(resultado: resultado, codigoRespuesta: codigo);
    _acciones[indice] = terminada;
    if (resultado == ResultadoAccion.aceptada) {
      _acciones.removeWhere(
        (a) =>
            a.id < id &&
            a.entidadId == terminada.entidadId &&
            (a.resultado == ResultadoAccion.rechazada ||
                a.resultado == ResultadoAccion.sinConfirmacion),
      );
    }
    _avisar();
  }

  Future<void> service(
      String domain, String service, Map<String, dynamic> data) async {
    if (_guest) {
      await _guestService(domain, service, data);
      return;
    }
    final objetivo = data['entity_id'];
    if (objetivo is String) Uso.i.anotar(objetivo);
    final accion = _iniciarAccion(domain, service, objetivo);
    try {
      final respuesta = await http
          .post(
            Uri.parse('$baseUrl/api/services/$domain/$service'),
            headers: _headers,
            body: jsonEncode(data),
          )
          .timeout(const Duration(seconds: 8));
      final aceptada =
          respuesta.statusCode >= 200 && respuesta.statusCode < 300;
      _terminarAccion(
        accion,
        aceptada ? ResultadoAccion.aceptada : ResultadoAccion.rechazada,
        codigo: respuesta.statusCode,
      );
    } catch (_) {
      _terminarAccion(accion, ResultadoAccion.sinConfirmacion);
    }
    if (_ws == null) await _cargarEstados();
  }

  Future<void> _guestService(
      String domain, String serviceName, Map<String, dynamic> data) async {
    final raw = data['entity_id'];
    final ids = raw is List
        ? raw.map((e) => e.toString()).toList()
        : (raw is String ? [raw] : <String>[]);
    if (ids.isEmpty) return;
    final extra = Map<String, dynamic>.from(data)..remove('entity_id');
    for (final entityId in ids) {
      if (!entities.containsKey(entityId)) continue;
      Uso.i.anotar(entityId);
      final accion = _iniciarAccion(domain, serviceName, entityId);
      try {
        final respuesta = await _http
            .post(
              Uri.parse('$baseUrl/v1/guest/actions'),
              headers: _headers,
              body: jsonEncode({
                'entity_id': entityId,
                'service': serviceName,
                'data': extra
              }),
            )
            .timeout(const Duration(seconds: 8));
        if (respuesta.statusCode == 401) {
          _terminarAccion(accion, ResultadoAccion.rechazada, codigo: 401);
          _guestCaducado();
          return;
        }
        _terminarAccion(
          accion,
          respuesta.statusCode >= 200 && respuesta.statusCode < 300
              ? ResultadoAccion.aceptada
              : ResultadoAccion.rechazada,
          codigo: respuesta.statusCode,
        );
      } catch (_) {
        _terminarAccion(accion, ResultadoAccion.sinConfirmacion);
      }
    }
    await _cargarEstadosGuest();
  }

  /// Orden al momento: sale por la conexión que ya está abierta y no espera respuesta.
  /// Es lo que usa el mando de la tele para que cada pulsación sea instantánea.
  void ya(String domain, String service, Map<String, dynamic> data) {
    final objetivo = data['entity_id'];
    if (objetivo is String) Uso.i.anotar(objetivo);
    if (_ws == null) {
      this.service(domain, service, data);
      return;
    }
    final accion = _iniciarAccion(domain, service, objetivo);
    unawaited(
      _pedirAccion(
        {
          'type': 'call_service',
          'domain': domain,
          'service': service,
          'service_data': data
        },
        espera: const Duration(seconds: 8),
      ).then((resultado) {
        final estado = resultado == null
            ? ResultadoAccion.sinConfirmacion
            : (resultado
                ? ResultadoAccion.aceptada
                : ResultadoAccion.rechazada);
        _terminarAccion(accion, estado);
      }),
    );
  }

  /// Mando asociado a una tarjeta concreta de televisión. Evita que, en casas
  /// con varias teles, el botón de una tarjeta abra el mando de otra.
  HaEntity? mandoParaTele(HaEntity tele) {
    final nombreTele = '${tele.name} ${tele.id}'.toLowerCase();
    final pareceTele = tele.attributes['aure_tv_agrupada'] == true ||
        tele.attributes['device_class'] == 'tv' ||
        RegExp(r'(^|[._ ])(tv|tele|televisor|televisión|television|bravia)([._ ]|$)')
            .hasMatch(nombreTele);
    if (!pareceTele) return null;
    final miembros = (tele.attributes['aure_endpoints_media'] as List?)
            ?.map((e) => e.toString())
            .toSet() ??
        {tele.id};
    final dispositivos =
        miembros.map((id) => _dispositivoDe[id]).whereType<String>().toSet();
    final remotos = entities.values
        .where((e) => e.domain == 'remote' && e.state != 'unavailable')
        .where((e) => soloAreas == null || soloAreas!.contains(areaOf(e.id)))
        .toList();
    final mismoDispositivo = remotos
        .where((e) => dispositivos.contains(_dispositivoDe[e.id]))
        .toList();
    if (mismoDispositivo.length == 1) return mismoDispositivo.single;
    final area = areaOf(tele.id);
    if (area != null) {
      final mismaArea = remotos.where((e) => areaOf(e.id) == area).toList();
      if (mismaArea.length == 1) return mismaArea.single;
    }
    return remotos.length == 1 ? remotos.single : null;
  }

  /// El mando de la tele (Android TV / Google TV), si la casa tiene uno.
  HaEntity? get mandoTele {
    HaEntity? mejor;
    for (final e in entities.values) {
      if (e.domain != 'remote' || e.state == 'unavailable') continue;
      if (soloAreas != null && !soloAreas!.contains(areaOf(e.id))) continue;
      if (mejor == null || e.attributes.containsKey('current_activity'))
        mejor = e;
    }
    return mejor;
  }

  /// La tele que va con ese mando (la misma, vista como reproductor).
  HaEntity? teleDelMando(HaEntity mando) {
    final candidatos = entities.values
        .where((e) => e.domain == 'media_player' && e.state != 'unavailable')
        .where((e) => !e.name.toLowerCase().contains('(cast)'))
        .toList();
    final dispositivo = _dispositivoDe[mando.id];
    if (dispositivo != null) {
      final mismoDispositivo =
          candidatos.where((e) => _dispositivoDe[e.id] == dispositivo).toList();
      if (mismoDispositivo.length == 1) return mismoDispositivo.single;
    }
    final base = mando.id.split('.').last;
    final nombreExacto =
        candidatos.where((e) => e.id.split('.').last == base).toList();
    if (nombreExacto.length == 1) return nombreExacto.single;
    final mismoNombre =
        candidatos.where((e) => e.id.split('.').last.startsWith(base)).toList();
    if (mismoNombre.length == 1) return mismoNombre.single;
    final area = areaOf(mando.id);
    if (area != null) {
      final mismaArea = candidatos.where((e) => areaOf(e.id) == area).toList();
      if (mismaArea.length == 1) return mismaArea.single;
    }
    return null;
  }

  /// Lo que está sonando o viéndose en esa tele por Cast (título, portada), si lo hay.
  HaEntity? castDelMando(HaEntity mando) {
    final candidatos = entities.values
        .where((e) => e.domain == 'media_player' && e.state != 'unavailable')
        .where((e) =>
            _plataformaDe[e.id] == 'cast' ||
            e.name.toLowerCase().contains('(cast)'))
        .toList();
    final dispositivo = _dispositivoDe[mando.id];
    if (dispositivo != null) {
      final mismoDispositivo =
          candidatos.where((e) => _dispositivoDe[e.id] == dispositivo).toList();
      if (mismoDispositivo.length == 1) return mismoDispositivo.single;
    }
    final base = mando.id.split('.').last;
    final nombreExacto =
        candidatos.where((e) => e.id.split('.').last == base).toList();
    if (nombreExacto.length == 1) return nombreExacto.single;
    final mismoNombre =
        candidatos.where((e) => e.id.split('.').last.startsWith(base)).toList();
    if (mismoNombre.length == 1) return mismoNombre.single;
    final area = areaOf(mando.id);
    if (area != null) {
      final mismaArea = candidatos.where((e) => areaOf(e.id) == area).toList();
      if (mismaArea.length == 1) return mismaArea.single;
    }
    return null;
  }

  /// Pide algo a la casa y devuelve la respuesta de la acción (previsión del tiempo, agenda…).
  Future<Map<String, dynamic>?> accionConRespuesta(
      String domain, String service,
      {Map<String, dynamic> datos = const {},
      Map<String, dynamic>? objetivo}) async {
    final r = await _pedir({
      'type': 'call_service',
      'domain': domain,
      'service': service,
      'service_data': datos,
      if (objetivo != null) 'target': objetivo,
      'return_response': true,
    });
    if (r is Map && r['response'] is Map)
      return Map<String, dynamic>.from(r['response'] as Map);
    return null;
  }

  /// Enciende o apaga, actualizando la pantalla al instante.
  Future<void> toggle(HaEntity e) async {
    final estabaEncendido = e.isOn;
    entities[e.id] = e.withState(estabaEncendido ? 'off' : 'on');
    _avisar();
    final dominio = {'light', 'switch', 'fan'}.contains(e.domain)
        ? e.domain
        : 'homeassistant';
    await service(
        dominio, estabaEncendido ? 'turn_off' : 'turn_on', {'entity_id': e.id});
  }

  static const _modosColor = {'color_temp', 'hs', 'rgb', 'rgbw', 'rgbww', 'xy'};

  bool _admiteTono(HaEntity e) {
    final modos = e.attributes['supported_color_modes'];
    return modos is List && modos.any(_modosColor.contains);
  }

  /// Enciende todas las luces a un brillo y, si se indica, a un tono (en kelvin).
  Future<void> lucesA(double nivel, {int? kelvin}) async {
    final brillo = (nivel * 100).round();
    if (kelvin == null) {
      final ids = idsOf('light');
      if (ids.isEmpty) return;
      await service(
          'light', 'turn_on', {'entity_id': ids, 'brightness_pct': brillo});
      return;
    }
    final conTono = idsOf('light', _admiteTono);
    final sinTono = idsOf('light', (e) => !_admiteTono(e));
    if (conTono.isNotEmpty) {
      await service('light', 'turn_on', {
        'entity_id': conTono,
        'brightness_pct': brillo,
        'color_temp_kelvin': kelvin,
      });
    }
    if (sinTono.isNotEmpty) {
      await service(
          'light', 'turn_on', {'entity_id': sinTono, 'brightness_pct': brillo});
    }
  }

  /// Pone a una temperatura todos los climatizadores que lo permiten.
  Future<void> climaA(double temperatura) async {
    final ids = idsOf('climate', (e) => e.attributes['temperature'] is num);
    if (ids.isEmpty) return;
    await service('climate', 'set_temperature',
        {'entity_id': ids, 'temperature': temperatura});
  }

  /// Guarda una escena en Home Assistant. Devuelve un error o null si ha ido bien.
  Future<String?> guardarEscena(String nombre, String icono,
      Map<String, Map<String, dynamic>> entidades) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/config/scene/config/$id'),
            headers: _headers,
            body: jsonEncode({
              'id': id,
              'name': nombre,
              'icon': icono,
              'entities': entidades
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 401 || res.statusCode == 403)
        return t('editor.sinPermiso');
      if (res.statusCode != 200) return t('editor.error');
      return null;
    } catch (_) {
      return t('editor.error');
    }
  }

  /// Borra una escena creada desde la app o desde el editor de Home Assistant.
  Future<bool> borrarEscena(HaEntity escena) async {
    final id = escena.attributes['id'];
    if (id == null) return false;
    try {
      final res = await http
          .delete(Uri.parse('$baseUrl/api/config/scene/config/$id'),
              headers: _headers)
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> apagarLuces() async {
    final ids = idsOf('light', (e) => e.isOn);
    if (ids.isEmpty) return;
    await service('light', 'turn_off', {'entity_id': ids});
  }

  Future<void> bajarPersianas() async {
    final ids = idsOf('cover', (e) => e.state != 'closed');
    if (ids.isEmpty) return;
    await service('cover', 'close_cover', {'entity_id': ids});
  }

  Future<void> pausarMusica() async {
    final ids = idsOf('media_player', (e) => e.state == 'playing');
    if (ids.isEmpty) return;
    await service('media_player', 'media_pause', {'entity_id': ids});
  }

  /// Lanza un evento en Home Assistant (requiere ser administrador).
  void lanzarEvento(String tipo, Map<String, dynamic> datos) {
    _enviar({'type': 'fire_event', 'event_type': tipo, 'event_data': datos});
  }

  /// Igual que [lanzarEvento], pero espera la confirmación del servidor.
  /// Devuelve false si no hay conexión, faltan permisos o vence el plazo.
  Future<bool> lanzarEventoConfirmado(
    String tipo,
    Map<String, dynamic> datos, {
    Duration espera = const Duration(seconds: 8),
  }) async {
    if (!esAdmin || status != HaStatus.connected) return false;
    try {
      final resultado = await _pedir(
        {'type': 'fire_event', 'event_type': tipo, 'event_data': datos},
        espera: espera,
      );
      return resultado != null;
    } catch (_) {
      return false;
    }
  }

  /// Configuración de un script de la casa, o null si no existe.
  Future<Map<String, dynamic>?> leerScript(String id) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/config/script/config/$id'),
              headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<bool> existeScript(String id) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/config/script/config/$id'),
              headers: _headers)
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> guardarScript(String id, Map<String, dynamic> config) async {
    try {
      final res = await http
          .post(Uri.parse('$baseUrl/api/config/script/config/$id'),
              headers: _headers, body: jsonEncode(config))
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // ---------- Automatizaciones creadas por Auré dentro de Home Assistant ----------

  /// Configuración de una automatización de la casa, o null si no existe.
  Future<Map<String, dynamic>?> leerAutomatizacion(String id) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/config/automation/config/$id'),
              headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<bool> existeAutomatizacion(String id) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/config/automation/config/$id'),
              headers: _headers)
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Guarda una automatización. Devuelve un error o null si ha ido bien.
  Future<String?> guardarAutomatizacion(
      String id, Map<String, dynamic> config) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/config/automation/config/$id'),
            headers: _headers,
            body: jsonEncode({'id': id, ...config}),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 401 || res.statusCode == 403)
        return t('editor.sinPermiso');
      if (res.statusCode != 200) return t('auto.error');
      return null;
    } catch (_) {
      return t('auto.error');
    }
  }

  Future<bool> borrarAutomatizacion(String id) async {
    try {
      final res = await http
          .delete(Uri.parse('$baseUrl/api/config/automation/config/$id'),
              headers: _headers)
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  List<String> get personasEntidades =>
      entities.keys.where((k) => k.startsWith('person.')).toList();

  /// Llegada automática: al llegar alguien y ser de noche, la casa enciende la bienvenida.
  Future<String?> activarLlegada(
      {required double brillo, required double temperatura}) async {
    final quienes = personasEntidades;
    if (quienes.isEmpty) return t('auto.sinPersonas');
    final luces = idsOf('light');
    final climas = idsOf('climate', (e) => e.attributes['temperature'] is num);
    return guardarAutomatizacion('aure_llegada', {
      'alias': 'Auré · Bienvenida al llegar',
      'description':
          'Enciende la casa cuando llega alguien y ya es de noche. Creada por la app Auré.',
      'triggers': [
        {'trigger': 'state', 'entity_id': quienes, 'to': 'home'},
      ],
      'conditions': [
        {
          'condition': 'or',
          'conditions': [
            {
              'condition': 'sun',
              'after': 'sunset',
              'after_offset': '-00:30:00'
            },
            {'condition': 'sun', 'before': 'sunrise'},
          ],
        },
      ],
      'actions': [
        if (luces.isNotEmpty)
          {
            'action': 'light.turn_on',
            'target': {'entity_id': luces},
            'data': {'brightness_pct': (brillo * 100).round()},
          },
        if (climas.isNotEmpty)
          {
            'action': 'climate.set_temperature',
            'target': {'entity_id': climas},
            'data': {'temperature': temperatura},
          },
      ],
      'mode': 'single',
    });
  }

  /// Modo vacaciones: enciende y apaga luces a horas naturales para que parezca que hay alguien.
  Future<String?> activarVacaciones() async {
    final luces = idsOf('light');
    if (luces.isEmpty) return t('auto.sinLuces');
    return guardarAutomatizacion('aure_vacaciones', {
      'alias': 'Auré · Modo vacaciones',
      'description': 'Simula que hay alguien en casa. Creada por la app Auré.',
      'triggers': [
        {'trigger': 'time_pattern', 'minutes': '/25', 'id': 'simular'},
        {'trigger': 'time', 'at': '23:40:00', 'id': 'apagar'},
      ],
      'conditions': [],
      'actions': [
        {
          'choose': [
            {
              'conditions': [
                {'condition': 'trigger', 'id': 'apagar'},
              ],
              'sequence': [
                {
                  'action': 'light.turn_off',
                  'target': {'entity_id': luces}
                },
              ],
            },
            {
              'conditions': [
                {'condition': 'trigger', 'id': 'simular'},
                {
                  'condition': 'sun',
                  'after': 'sunset',
                  'after_offset': '-00:20:00'
                },
                {'condition': 'time', 'before': '23:30:00'},
              ],
              'sequence': [
                {
                  'delay': {'minutes': '{{ range(0, 10) | random }}'},
                },
                {
                  'action': 'light.toggle',
                  'target': {
                    'entity_id': '{{ ${jsonEncode(luces)} | random }}'
                  },
                },
              ],
            },
          ],
        },
      ],
      'mode': 'single',
    });
  }

  /// Revisión de buenas noches: qué se ha quedado abierto.
  List<String> revisionNoche() {
    const aberturas = {'door', 'window', 'opening', 'garage_door'};
    final abiertos = <String>[];
    for (final e in entities.values) {
      if (e.domain == 'binary_sensor' &&
          aberturas.contains(e.attributes['device_class']) &&
          e.state == 'on') {
        abiertos.add(e.name);
      }
      if (e.domain == 'lock' && e.state == 'unlocked') abiertos.add(e.name);
      if (e.domain == 'cover' &&
          e.attributes['device_class'] == 'garage' &&
          e.state == 'open') abiertos.add(e.name);
    }
    return abiertos;
  }

  // ---------- Personas, cámaras, música, pilas ----------

  /// Las personas de la casa (entidades person.*), con su estado: home, not_home o una zona.
  List<HaEntity> get personasEstado {
    final lista = entities.values.where((e) => e.domain == 'person').toList();
    lista.sort((a, b) => a.name.compareTo(b.name));
    return lista;
  }

  List<HaEntity> get camaras {
    final lista = entities.values
        .where((e) => e.domain == 'camera' && e.state != 'unavailable')
        .where((e) => soloAreas == null || soloAreas!.contains(areaOf(e.id)))
        .toList();
    lista.sort((a, b) => a.name.compareTo(b.name));
    return lista;
  }

  List<HaEntity> get altavoces =>
      devices.where((e) => e.domain == 'media_player').toList();

  /// Sensores con pila: (entidad, porcentaje o null si solo avisa de "baja").
  List<(HaEntity, double?)> get pilas {
    final lista = <(HaEntity, double?)>[];
    for (final e in entities.values) {
      if (e.attributes['device_class'] != 'battery') continue;
      if (e.domain == 'sensor') {
        final v = double.tryParse(e.state);
        if (v != null) lista.add((e, v));
      } else if (e.domain == 'binary_sensor') {
        lista.add((e, e.state == 'on' ? 5.0 : null));
      }
    }
    lista.sort((a, b) => (a.$2 ?? 100).compareTo(b.$2 ?? 100));
    return lista;
  }

  /// Aparatos que no responden (para el modo instalador).
  List<HaEntity> get noResponden {
    const importan = {
      ...controlables,
      'sensor',
      'binary_sensor',
      'camera',
      'assist_satellite',
      'lock',
      'alarm_control_panel'
    };
    return entities.values
        .where((e) => e.state == 'unavailable' && importan.contains(e.domain))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Foto actual de una cámara.
  Future<Uint8List?> fotoCamara(String id) async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/api/camera_proxy/$id'),
          headers: {
            'Authorization': 'Bearer $token'
          }).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty)
        return res.bodyBytes;
    } catch (_) {}
    return null;
  }

  /// Cámara que mejor encaja con algo (por ejemplo, el timbre): la de su estancia o la de la entrada.
  HaEntity? camaraPara(String? entidad) {
    final todas = camaras;
    if (todas.isEmpty) return null;
    final area = entidad == null ? null : areaOf(entidad);
    for (final c in todas) {
      if (area != null && areaOf(c.id) == area) return c;
    }
    final entrada = RegExp(
        r'puerta|door|entrada|front|timbre|bell|porch|calle|street',
        caseSensitive: false);
    for (final c in todas) {
      if (entrada.hasMatch(c.id) || entrada.hasMatch(c.name)) return c;
    }
    return todas.first;
  }

  /// Lo que ha pasado en casa desde [desde] (registro de Home Assistant).
  Future<List<Map<String, dynamic>>> historial(DateTime desde) async {
    try {
      final res = await http
          .get(
              Uri.parse(
                  '$baseUrl/api/logbook/${desde.toUtc().toIso8601String()}'),
              headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return [];
      return [
        for (final e in jsonDecode(res.body) as List)
          Map<String, dynamic>.from(e as Map)
      ];
    } catch (_) {
      return [];
    }
  }

  // ---------- Modo instalador ----------

  /// Hace que las luces de una estancia parpadeen para saber cuáles son.
  Future<void> parpadear(String? areaId) async {
    final luces = [
      for (final e in inArea(areaId))
        if (e.domain == 'light') e.id
    ];
    if (luces.isEmpty) return;
    await service('light', 'turn_on', {'entity_id': luces, 'flash': 'short'});
  }

  /// Habla por los altavoces de los puntos de voz de una estancia.
  Future<void> probarVoz(String? areaId, String mensaje) async {
    final micros = [for (final e in satelitesEn(areaId)) e.id];
    if (micros.isEmpty) return;
    await service('assist_satellite', 'announce',
        {'entity_id': micros, 'message': mensaje});
  }

  /// Saludo en voz alta al llegar cada persona (por los altavoces de los puntos de voz).
  Future<String?> activarSaludoLlegada() async {
    final quienes = personasEntidades;
    if (quienes.isEmpty) return t('auto.sinPersonas');
    final micros = [for (final e in satelitesEn(null)) e.id];
    if (micros.isEmpty) return t('auto.sinMicros');
    return guardarAutomatizacion('aure_saludo', {
      'alias': 'Auré · Saludar al llegar',
      'description':
          'Auré saluda por su nombre a cada persona que llega a casa. Creada por la app Auré.',
      'triggers': [
        {
          'trigger': 'state',
          'entity_id': quienes,
          'from': 'not_home',
          'to': 'home'
        },
      ],
      'actions': [
        {'delay': '00:00:40'},
        {
          'action': 'assist_satellite.announce',
          'target': {'entity_id': micros},
          'data': {'message': t('auto.saludoMensaje')},
        },
      ],
      'mode': 'queued',
    });
  }

  // ---------- Rutinas creadas hablando ----------

  /// Crea una rutina: a la hora [hora]:[minuto] (los [dias], vacío = todos) hace lo que dice [orden].
  Future<String?> crearRutina({
    required int hora,
    required int minuto,
    required List<String> dias,
    required String orden,
    required String descripcion,
  }) {
    final id = 'aure_rutina_${DateTime.now().millisecondsSinceEpoch}';
    final hh = hora.toString().padLeft(2, '0');
    final mm = minuto.toString().padLeft(2, '0');
    return guardarAutomatizacion(id, {
      'alias': 'Auré · $descripcion',
      'description': 'Rutina creada hablando con Auré: «$orden».',
      'triggers': [
        {'trigger': 'time', 'at': '$hh:$mm:00'},
      ],
      'conditions': [
        if (dias.isNotEmpty) {'condition': 'time', 'weekday': dias},
      ],
      'actions': [
        // La orden se le da al asistente de la casa, igual que si se la dijeras en ese momento.
        {
          'action': 'conversation.process',
          'data': {
            'text': orden,
            'language': I18n.i.codigo,
            if (agente != null) 'agent_id': agente
          },
        },
      ],
      'mode': 'single',
    });
  }

  /// Rutinas creadas desde Auré: (id de la automatización, nombre, entidad).
  List<(String, String, HaEntity)> get rutinas {
    final lista = <(String, String, HaEntity)>[];
    for (final e in entities.values) {
      if (e.domain != 'automation') continue;
      final id = e.attributes['id']?.toString() ?? '';
      if (!id.startsWith('aure_rutina_')) continue;
      lista.add((id, e.name.replaceFirst('Auré · ', ''), e));
    }
    lista.sort((a, b) => a.$2.compareTo(b.$2));
    return lista;
  }

  /// Última orden que resolvió la IA y que se puede guardar como atajo instantáneo.
  Aprendible? ultimoAprendible;

  static const _dominiosAprendibles = {
    'light',
    'switch',
    'fan',
    'cover',
    'climate',
    'media_player',
    'input_boolean'
  };

  Map<String, String> _fotoControlables() => {
        for (final e in entities.values)
          if (_dominiosAprendibles.contains(e.domain))
            e.id: jsonEncode([
              e.state,
              e.attributes['brightness'],
              e.attributes['rgb_color'],
              e.attributes['color_temp_kelvin'],
              e.attributes['current_position'],
              e.attributes['temperature']
            ]),
      };

  Future<void> _detectarAprendible(
      String frase, Map<String, String> antes, String respuesta) async {
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    final despues = _fotoControlables();
    final cambiadas = [
      for (final id in despues.keys)
        if (antes[id] != null &&
            antes[id] != despues[id] &&
            entities[id] != null)
          entities[id]!,
    ];
    if (cambiadas.isEmpty || cambiadas.length > 12) return;
    // Poner música, vídeos o apps no se puede repetir copiando cómo quedó la casa
    // (solo se vería "tele encendida"): eso no se ofrece como atajo.
    final f = '$frase $respuesta'.toLowerCase();
    if (RegExp(
            r'canci[óo]n|m[úu]sica|v[íi]deo|youtube|spotify|netflix|reproduc|playlist|disco|serie|pel[íi]cula|episodio|cap[íi]tulo')
        .hasMatch(f)) return;
    if (cambiadas.every(
        (e) => e.domain == 'media_player' || e.domain == 'remote')) return;
    ultimoAprendible = Aprendible(frase, cambiadas, respuesta);
    notifyListeners();
  }

  /// Guarda la última orden de la IA como atajo: la próxima vez la casa queda igual, al instante.
  Future<String?> guardarAprendible() async {
    final a = ultimoAprendible;
    if (a == null) return null;
    ultimoAprendible = null;
    final acciones = <Map<String, dynamic>>[];
    for (final e in a.entidades) {
      final at = e.attributes;
      switch (e.domain) {
        case 'light':
          if (!e.isOn) {
            acciones.add({
              'action': 'light.turn_off',
              'target': {'entity_id': e.id}
            });
          } else {
            final modo = at['color_mode']?.toString();
            acciones.add({
              'action': 'light.turn_on',
              'target': {'entity_id': e.id},
              'data': {
                if (at['brightness'] is num) 'brightness': at['brightness'],
                if (modo == 'color_temp' && at['color_temp_kelvin'] is num)
                  'color_temp_kelvin': at['color_temp_kelvin'],
                if (modo != 'color_temp' &&
                    modo != 'brightness' &&
                    modo != 'onoff' &&
                    at['rgb_color'] is List)
                  'rgb_color': at['rgb_color'],
              },
            });
          }
        case 'cover':
          if (at['current_position'] is num) {
            acciones.add({
              'action': 'cover.set_cover_position',
              'target': {'entity_id': e.id},
              'data': {'position': at['current_position']}
            });
          } else {
            acciones.add({
              'action': e.state == 'closed'
                  ? 'cover.close_cover'
                  : 'cover.open_cover',
              'target': {'entity_id': e.id}
            });
          }
        case 'climate':
          acciones.add({
            'action': 'climate.set_hvac_mode',
            'target': {'entity_id': e.id},
            'data': {'hvac_mode': e.state}
          });
          if (at['temperature'] is num) {
            acciones.add({
              'action': 'climate.set_temperature',
              'target': {'entity_id': e.id},
              'data': {'temperature': at['temperature']}
            });
          }
        default:
          final encendido = e.state == 'on' ||
              e.state == 'playing' ||
              e.state == 'idle' ||
              e.state == 'paused';
          acciones.add({
            'action': '${e.domain}.turn_${encendido ? 'on' : 'off'}',
            'target': {'entity_id': e.id}
          });
      }
    }
    for (final ac in acciones) {
      ac['continue_on_error'] = true;
    }
    final frase =
        a.frase.toLowerCase().replaceAll(RegExp(r'[¿?¡!.,]'), '').trim();
    final normal = normalizarOrden(a.frase);
    return guardarAutomatizacion(
        'aure_atajo_${DateTime.now().millisecondsSinceEpoch}', {
      'alias': 'Auré · Atajo · ${a.frase}',
      'description': 'Aprendido de una orden que resolvió la IA.',
      'mode': 'parallel',
      'triggers': [
        {
          'trigger': 'conversation',
          'command': {frase, if (normal.isNotEmpty) normal}.toList(),
        },
      ],
      'conditions': [],
      'actions': [
        ...acciones,
        {
          'set_conversation_response':
              a.respuesta.trim().isEmpty ? t('talk.hecho') : a.respuesta.trim()
        },
      ],
    });
  }

  /// Atajos de voz creados desde la app: (id de la automatización, primera frase, entidad).
  List<(String, String, HaEntity)> get atajos {
    final lista = <(String, String, HaEntity)>[];
    for (final e in entities.values) {
      if (e.domain != 'automation') continue;
      final id = e.attributes['id']?.toString() ?? '';
      if (!id.startsWith('aure_atajo_')) continue;
      lista.add((id, e.name.replaceFirst('Auré · Atajo · ', ''), e));
    }
    lista.sort((a, b) => a.$2.compareTo(b.$2));
    return lista;
  }

  /// "Cuando diga [frases], haz [órdenes]". Cada orden se le pasa primero al asistente de serie
  /// (instantáneo) y, si no la entiende, a la IA. Responde [respuesta] o "Hecho.".
  Future<String?> crearAtajo(
      {required List<String> frases,
      required List<String> ordenes,
      String respuesta = ''}) {
    final id = 'aure_atajo_${DateTime.now().millisecondsSinceEpoch}';
    final limpias = frases
        .map((f) => f.toLowerCase().replaceAll(RegExp(r'[¿?¡!.,]'), '').trim())
        .where((f) => f.isNotEmpty)
        .toList();
    return guardarAutomatizacion(id, {
      'alias': 'Auré · Atajo · ${frases.first}',
      'description': 'Atajo de voz creado desde la app de Auré.',
      'mode': 'parallel',
      'triggers': [
        {
          'trigger': 'conversation',
          'command': [
            for (final f in limpias) ...[f, '[oye] [auré|aure] $f [por favor]']
          ],
        },
      ],
      'conditions': [],
      'actions': [
        for (final orden in ordenes) ...[
          {
            'action': 'conversation.process',
            'data': {
              'text': orden,
              'language': I18n.i.codigo,
              'agent_id': 'conversation.home_assistant'
            },
            'response_variable': 'r',
            'continue_on_error': true,
          },
          {
            'if': [
              {
                'condition': 'template',
                'value_template':
                    "{{ r is not defined or r.response is not defined or r.response.response_type == 'error' }}",
              },
            ],
            'then': [
              {
                'action': 'conversation.process',
                'data': {
                  'text': orden,
                  'language': I18n.i.codigo,
                  if (agente != null) 'agent_id': agente
                },
                'continue_on_error': true,
              },
            ],
          },
        ],
        {
          'set_conversation_response':
              respuesta.isEmpty ? t('talk.hecho') : respuesta
        },
      ],
    });
  }

  // ---------- Invitados v2 (solo eventos autenticados de Home Assistant) ----------

  String _requestIdInvitado() {
    final random = math.Random.secure();
    return List.generate(
            32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<Map<String, dynamic>?> _eventoInvitado(
    String pedido,
    String respuesta,
    Map<String, dynamic> datos, {
    Duration espera = const Duration(seconds: 12),
  }) async {
    if (_guest || !esAdmin || status != HaStatus.connected) return null;
    final requestId = _requestIdInvitado();
    final completer = Completer<Map<String, dynamic>?>();
    void oyente(String tipo, Map<String, dynamic> evento) {
      if (tipo == respuesta &&
          evento['request_id']?.toString() == requestId &&
          !completer.isCompleted) {
        completer.complete(evento);
      }
    }

    escucharEventos(oyente);
    try {
      final enviado = await lanzarEventoConfirmado(
          pedido, {'request_id': requestId, ...datos});
      if (!enviado) return null;
      return await completer.future.timeout(espera, onTimeout: () => null);
    } finally {
      dejarDeEscucharEventos(oyente);
    }
  }

  Future<Map<String, dynamic>?> crearInvitacion({
    required List<String> areas,
    required List<String> scopes,
    required int ttlSeconds,
  }) {
    if (areas.isEmpty || scopes.isEmpty || ttlSeconds <= 0)
      return Future.value(null);
    return _eventoInvitado('aure_guest_create', 'aure_guest_created', {
      'areas': areas,
      'scopes': scopes,
      'ttl_seconds': ttlSeconds,
    });
  }

  Future<List<Map<String, dynamic>>> listarInvitaciones() async {
    final evento =
        await _eventoInvitado('aure_guest_list', 'aure_guest_listed', const {});
    final raw = evento?['invitations'] ?? evento?['guests'] ?? evento?['items'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item)
    ];
  }

  Future<bool> revocarInvitacion(String id) async {
    if (id.isEmpty) return false;
    final evento = await _eventoInvitado(
        'aure_guest_revoke', 'aure_guest_revoked', {'invitation_id': id});
    return evento != null && evento['ok'] != false;
  }

  /// Palabra con la que despiertan los micrófonos de la casa ("Okay Nabu"…), o null si no hay micrófonos.
  String? palabraActual;

  Future<void> _cargarPalabra() async {
    final micros = satelitesEn(null);
    if (micros.isEmpty) return;
    final config = await palabrasActivacion(micros.first.id);
    if (config == null || config.$2.isEmpty) return;
    for (final (id, nombre) in config.$1) {
      if (id == config.$2.first) palabraActual = nombre;
    }
    _avisar();
  }

  /// Agente de conversación del asistente preferido de la casa (por ejemplo, Haspeer).
  /// Si es null, Home Assistant usa su asistente de serie.
  String? agente;

  /// Mira qué asistente está marcado como preferido en Ajustes → Asistentes de voz
  /// y usa su "agente de conversación": así la app habla con el mismo cerebro que los micrófonos.
  Future<void> _cargarAgente() async {
    final r = await _pedir({'type': 'assist_pipeline/pipeline/list'});
    if (r is! Map) return;
    _agenteCargado = DateTime.now();
    final preferido = r['preferred_pipeline'];
    _pipeline = preferido?.toString();
    for (final p in (r['pipelines'] as List? ?? const [])) {
      if (p is Map && p['id'] == preferido) {
        final motor = p['conversation_engine']?.toString();
        agente = (motor == null ||
                motor.isEmpty ||
                motor == 'homeassistant' ||
                motor == 'conversation.home_assistant')
            ? null
            : motor;
        // "Preferir gestionar comandos localmente": lo sencillo lo resuelve Home Assistant al instante.
        primeroLocal = p['prefer_local_intents'] == true;
      }
    }
  }

  /// Si está activado en el asistente, las órdenes sencillas y las frases propias
  /// se resuelven primero en Home Assistant (instantáneo) y solo lo demás va a la IA.
  bool primeroLocal = false;

  DateTime? _agenteCargado;

  /// Relee el asistente preferido si hace rato que no se mira (por si se cambió en Home Assistant).
  Future<void> _refrescarAgente() async {
    final antes = _agenteCargado;
    if (antes == null) {
      await _cargarAgente();
    } else if (DateTime.now().difference(antes) > const Duration(minutes: 2)) {
      _cargarAgente(); // en segundo plano: no hace esperar a esta orden
    }
  }

  /// Envía una frase al agente indicado. Va por la conexión abierta (WebSocket), que es
  /// mucho más rápida que abrir una petición nueva cada vez; si no hay conexión, usa HTTP.
  Future<Map<String, dynamic>?> _procesar(String texto,
      {String? agenteId,
      String? conversacion,
      required Duration espera}) async {
    final cuerpo = <String, dynamic>{
      'text': texto,
      'language': I18n.i.codigo,
      if (agenteId != null) 'agent_id': agenteId,
      if (conversacion != null) 'conversation_id': conversacion,
    };
    if (_ws != null) {
      final r = await _pedir({'type': 'conversation/process', ...cuerpo},
          espera: espera);
      return r is Map ? Map<String, dynamic>.from(r) : null;
    }
    try {
      final res = await http
          .post(Uri.parse('$baseUrl/api/conversation/process'),
              headers: _headers, body: jsonEncode(cuerpo))
          .timeout(espera);
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Intenta resolver la frase con el asistente de serie (instantáneo). Devuelve null si no la entiende.
  Future<String?> _probarLocal(String texto) async {
    final primera = await _intentoLocal(texto);
    if (primera != null) return primera;
    // Segunda oportunidad: la misma orden dicha "a lo natural" ("¿puedes encender la luz, por favor?").
    final normal = normalizarOrden(texto);
    if (normal.isEmpty || normal == texto.trim().toLowerCase()) return null;
    return _intentoLocal(normal);
  }

  Future<String?> _intentoLocal(String texto) async {
    // Algunas órdenes (encender la tele y abrir una app) tardan unos segundos: hay que esperarlas,
    // si no, se reenvían a la IA y acaba diciendo que no puede conectar aunque ya esté hecho.
    final data = await _procesar(texto,
        agenteId: 'conversation.home_assistant',
        espera: const Duration(seconds: 20));
    final respuesta = data?['response'];
    if (respuesta is! Map || respuesta['response_type'] == 'error') return null;
    final voz =
        (respuesta['speech']?['plain']?['speech'] as String?)?.trim() ?? '';
    final exitos = respuesta['data']?['success'];
    if (exitos is List) {
      final ids = [
        for (final x in exitos)
          if (x is Map && x['type'] == 'entity' && x['id'] is String)
            x['id'] as String,
      ];
      if (ids.isNotEmpty) {
        _ultimasEntidades = ids;
        ids.forEach(Uso.i.anotar);
      }
    }
    _ultimaOrden = texto;
    _ultimaVez = DateTime.now();
    final accion = respuesta['response_type'] == 'action_done' &&
        voz.length <= 40 &&
        !voz.endsWith('?');
    if (accion) {
      ultimaFueAccion = true;
      unawaited(Costumbres.anotar(texto));
    }
    // Lo ha entendido y hecho, pero sin frase de respuesta: no hay que pasárselo a la IA.
    if (voz.isEmpty) return t('talk.hecho');
    return voz;
  }

  // ---------- Hablar con más naturalidad ----------

  /// "Sí", "no", "vale"… solo son para la casa si está esperando una respuesta (por ejemplo,
  /// "¿lo apago todo?"); si no, son respuestas a la IA y no hay que interceptarlas.
  static final _confirmacion = RegExp(
      r'^(s[ií]|no|vale|venga|dale|hazlo|claro|por favor|s[ií] por favor|no gracias|d[ée]jalo|d[ée]jalo as[ií]|no hace falta|ap[áa]galo|ap[áa]galo todo|s[ií] ap[áa]galo|s[ií] ap[áa]galo todo|no lo apagues)$');

  bool get _hayPendiente {
    final p = entities['input_text.aure_pendiente']?.state ?? '';
    final partes = p.split('|');
    if (partes.length < 2) return false;
    final ts = int.tryParse(partes[1]) ?? 0;
    return DateTime.now().millisecondsSinceEpoch ~/ 1000 - ts < 180;
  }

  /// Le dice a la casa quién está hablando (para el perfil de Netflix, el saludo, etc.).
  void _marcarQuienHabla() {
    if (!entities.containsKey('input_text.aure_quien_habla')) return;
    if (nombreHablante.isEmpty && perfilNetflix == 0) return;
    final ahora = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    _enviar({
      'type': 'call_service',
      'domain': 'input_text',
      'service': 'set_value',
      'service_data': {
        'entity_id': 'input_text.aure_quien_habla',
        'value': '${nombreHablante.replaceAll('|', ' ')}|$perfilNetflix|$ahora',
      },
    });
  }

  /// "Súbela", "apágala", "más", "otra vez", "y la del salón también": se refiere a lo último.
  Future<String?> _resolverContexto(String texto) async {
    final f = texto
        .toLowerCase()
        .replaceAll(RegExp(r'[¿?¡!.,;]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^(aur[eé] |oye )'), '')
        .replaceAll(RegExp(r' por favor$'), '');
    final vez = _ultimaVez;
    if (vez == null ||
        DateTime.now().difference(vez) > const Duration(minutes: 5))
      return null;
    final orden = _ultimaOrden;
    if (orden != null &&
        RegExp(r'^(otra vez|repite|rep[íi]telo|hazlo otra vez|lo mismo|de nuevo)$')
            .hasMatch(f)) {
      return _intentoLocal(orden);
    }
    // "y la del salón también" → la misma orden en otro sitio.
    final otro = RegExp(
            r'^y (?:en )?(?:la|el|las|los)? ?((?:de|del|en) .+?)(?: tambi[ée]n)?$')
        .firstMatch(f);
    if (orden != null && otro != null) {
      final palabras = normalizarOrden(orden).split(' ');
      if (palabras.length >= 3) {
        final base = palabras.take(3).join(' ');
        return _intentoLocal('$base ${otro.group(1)}');
      }
    }
    final ids = _ultimasEntidades.where(entities.containsKey).toList();
    if (ids.isEmpty) return null;
    String? accion;
    if (RegExp(
            r'^(enci[ée]ndel[ao]s?|ponl[ao]s?|enci[ée]ndel[ao]s? otra vez|vuelve a encenderl[ao]s?)$')
        .hasMatch(f)) {
      accion = 'on';
    } else if (RegExp(r'^(ap[áa]gal[ao]s?|qu[íi]tal[ao]s?|ap[áa]gal[ao]s? ya)$')
        .hasMatch(f)) {
      accion = 'off';
    } else if (RegExp(
            r'^(s[úu]bel[ao]s?|s[úu]bel[ao]s? (un poco|m[áa]s)|m[áa]s|m[áa]s (alta|alto|fuerte|luz|brillo|arriba)|un poco m[áa]s|sube un poco|sube m[áa]s)$')
        .hasMatch(f)) {
      accion = 'mas';
    } else if (RegExp(
            r'^(b[áa]jal[ao]s?|b[áa]jal[ao]s? (un poco|m[áa]s)|menos|menos (luz|brillo|volumen)|m[áa]s (baja|bajo|flojo|floja|suave)|un poco menos|baja un poco|baja m[áa]s)$')
        .hasMatch(f)) {
      accion = 'menos';
    }
    if (accion == null) return null;
    for (final id in ids) {
      final dominio = id.split('.').first;
      final e = entities[id]!;
      Future<void> s(String servicio,
              [Map<String, dynamic> extra = const {}]) =>
          service(dominio, servicio, {'entity_id': id, ...extra});
      switch ((dominio, accion)) {
        case ('light', 'on'):
          await s('turn_on');
        case ('light', 'off'):
          await s('turn_off');
        case ('light', 'mas'):
          await s('turn_on', {'brightness_step_pct': 25});
        case ('light', 'menos'):
          await s('turn_on', {'brightness_step_pct': -25});
        case ('media_player', 'on'):
          await s('turn_on');
        case ('media_player', 'off'):
          await s('turn_off');
        case ('media_player', 'mas'):
          await s('volume_up');
          await s('volume_up');
        case ('media_player', 'menos'):
          await s('volume_down');
          await s('volume_down');
        case ('cover', 'on' || 'mas'):
          await s('open_cover');
        case ('cover', 'off' || 'menos'):
          await s('close_cover');
        case ('climate', 'mas' || 'menos'):
          final actual = (e.attributes['temperature'] as num?)?.toDouble();
          if (actual != null)
            await s('set_temperature',
                {'temperature': actual + (accion == 'mas' ? 1 : -1)});
        case ('climate', 'on'):
          await s('turn_on');
        case ('climate', 'off'):
          await s('turn_off');
        case (_, 'on'):
          await s('turn_on');
        case (_, 'off'):
          await s('turn_off');
        default:
          return null;
      }
    }
    _ultimaVez = DateTime.now();
    ultimaFueAccion = true;
    return t('talk.hecho');
  }

  /// "Apaga la tele, baja la luz y pon el despertador a las 8": varias órdenes a la vez, en local.
  static final _verboOrden = RegExp(
      r'^(enciende|apaga|pon|sube|baja|abre|cierra|activa|desactiva|quita|para|silencia|añade|cambia|programa|despiértame|despiertame|recuérdame|recuerdame|avísame|avisame|cancela)\b');

  List<String>? _partirOrdenes(String texto) {
    final trozos = texto
        .split(RegExp(
            r'\s*,\s*|\s+y luego\s+|\s+y despu[ée]s\s+|\s+luego\s+|\s+y\s+',
            caseSensitive: false))
        .map((p) => normalizarOrden(p))
        .where((p) => p.isNotEmpty)
        .toList();
    if (trozos.length < 2 || trozos.length > 6) return null;
    if (!trozos.every(_verboOrden.hasMatch)) return null;
    return trozos;
  }

  /// La IA respondiendo "en directo": cada frase se entrega en cuanto está escrita,
  /// para que Auré empiece a hablar sin esperar a la respuesta entera.
  Future<Map<String, dynamic>?> _procesarEnVivo(String texto,
      {required void Function(String frase) alFrase,
      required Duration espera}) async {
    final ws = _ws;
    final pipeline = _pipeline;
    if (ws == null || pipeline == null) return null;
    final id = ++_siguienteId;
    final hecho = Completer<Map<String, dynamic>?>();
    var pendiente = '';
    var haHablado = false;
    void soltar({bool todo = false}) {
      while (true) {
        final m =
            RegExp(r'^(.+?[.!?…:])\s+', dotAll: true).firstMatch(pendiente);
        if (m == null) break;
        final frase = m.group(1)!.trim();
        pendiente = pendiente.substring(m.end);
        if (frase.isNotEmpty) {
          haHablado = true;
          alFrase(frase);
        }
      }
      if (todo && pendiente.trim().isNotEmpty) {
        haHablado = true;
        alFrase(pendiente.trim());
        pendiente = '';
      }
    }

    _flujos[id] = (ev) {
      final tipo = ev['type'];
      final datos = ev['data'];
      if (tipo == 'intent-progress' && datos is Map) {
        final delta = datos['chat_log_delta'];
        if (delta is Map) {
          if (delta['role'] == 'assistant' && pendiente.trim().isNotEmpty)
            soltar(todo: true);
          final trozo = delta['content'];
          if (trozo is String && trozo.isNotEmpty) {
            pendiente += trozo;
            soltar();
          }
        }
      } else if (tipo == 'intent-end') {
        soltar(todo: true);
        final salida = datos is Map ? datos['intent_output'] : null;
        if (!hecho.isCompleted)
          hecho.complete(
              salida is Map ? Map<String, dynamic>.from(salida) : null);
      } else if (tipo == 'error' || tipo == 'run-end') {
        if (!hecho.isCompleted) hecho.complete(null);
      }
    };
    ws.add(jsonEncode({
      'id': id,
      'type': 'assist_pipeline/run',
      'start_stage': 'intent',
      'end_stage': 'intent',
      'input': {'text': texto},
      'pipeline': pipeline,
      if (_conversacionId != null) 'conversation_id': _conversacionId,
    }));
    // Si no llega nada en [espera], se deja. Pero si ya ha empezado a hablar (por ejemplo,
    // "Déjame pensarlo un momento" antes de una tarea compleja), se le da hasta 3 minutos.
    final reloj = Stopwatch()..start();
    while (!hecho.isCompleted) {
      final limite = haHablado ? const Duration(minutes: 3) : espera;
      final queda = limite - reloj.elapsed;
      if (queda <= Duration.zero) break;
      await Future.any([
        hecho.future,
        Future<void>.delayed(queda > const Duration(seconds: 1)
            ? const Duration(seconds: 1)
            : queda)
      ]);
    }
    final r = hecho.isCompleted ? await hecho.future : null;
    // Deja de escuchar esta respuesta un poco después (pueden llegar los últimos avisos).
    Timer(const Duration(seconds: 5), () => _flujos.remove(id));
    return r;
  }

  /// Habla con el asistente de la casa, manteniendo el hilo de la conversación.
  /// [alPensar] se llama si la respuesta va a tardar (va a la IA y no llega enseguida),
  /// para que la app diga "un momento" mientras tanto.
  /// Sin internet (o sin IA): hasta cuándo no se vuelve a intentar con la IA.
  DateTime? _sinIaHasta;

  /// ¿Hay salida a internet? Comprobación rápida (1,5 s como mucho).
  static Future<bool> hayInternet() async {
    try {
      final r = await InternetAddress.lookup('one.one.one.one')
          .timeout(const Duration(milliseconds: 1500));
      return r.isNotEmpty && r.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<String> talk(String texto,
      {void Function()? alPensar, void Function(String frase)? alFrase}) async {
    ultimoAprendible = null;
    ultimaFueAccion = false;
    _marcarQuienHabla();
    await _refrescarAgente();
    final contexto = await _resolverContexto(texto);
    if (contexto != null) return contexto;
    final limpio =
        texto.toLowerCase().replaceAll(RegExp(r'[¿?¡!.,]'), '').trim();
    final esConfirmacion = _confirmacion.hasMatch(limpio);
    var prefijo = '';
    if (agente != null && primeroLocal && (!esConfirmacion || _hayPendiente)) {
      final rapida = await _probarLocal(texto);
      if (rapida != null && rapida.trim().isNotEmpty) return rapida;
      final partes = _partirOrdenes(texto);
      if (partes != null) {
        final resultados = await Future.wait(partes.map(_intentoLocal));
        final hechas = <String>[];
        final faltan = <String>[];
        for (var i = 0; i < partes.length; i++) {
          final r = resultados[i];
          r == null ? faltan.add(partes[i]) : hechas.add(r);
        }
        if (hechas.isNotEmpty && faltan.isEmpty) {
          ultimaFueAccion = hechas.length > 1 || ultimaFueAccion;
          return hechas.length > 2
              ? t('talk.hechoVarias', {'n': '${hechas.length}'})
              : hechas.join(' ');
        }
        if (hechas.isNotEmpty) {
          // Lo que no ha sabido hacer al momento se lo pide a la IA.
          prefijo = '${hechas.join(' ')} ';
          texto = faltan.join(' y ');
        }
      }
    }
    ultimaFueAccion = false;
    // Sin internet: lo de la casa ya se ha intentado arriba (funciona sin internet); la IA no.
    final caida = _sinIaHasta;
    if (caida != null && DateTime.now().isBefore(caida)) {
      if (!await hayInternet()) return prefijo + t('talk.sinInternet');
      _sinIaHasta = null;
      Voz.i.sinInternet = false;
    }
    // "Aprende que cuando diga X, haz Y": se guarda como atajo instantáneo (solo el propietario).
    final aprende = RegExp(
            r'^(?:oye\s+)?(?:aur[eé]\s*,?\s*)?(?:apr[eé]ndete|aprende)\s+que\s+cuando\s+(?:te\s+)?diga\s+(.+?)\s*,?\s+(?:haz|hagas|es|significa|quiero decir|tienes que)\s+(.+)$',
            caseSensitive: false)
        .firstMatch(texto.trim().replaceAll(RegExp(r'[¿?¡!.]'), ''));
    if (aprende != null && esAdmin) {
      final frase =
          aprende.group(1)!.replaceAll(RegExp(r'^[«"]|[»"]$'), '').trim();
      final orden = aprende.group(2)!.trim();
      final error = await crearAtajo(
          frases: [frase],
          ordenes: orden.split(RegExp(r'\s+y (?:luego|después|despues)\s+')));
      return error ?? 'Aprendido. Cuando digas «$frase», haré: $orden.';
    }
    final antes = _fotoControlables();
    // Una IA grande puede tardar más que el asistente de serie.
    final aviso = alPensar == null
        ? null
        : Timer(const Duration(milliseconds: 700), alPensar);
    var enDirecto = false;
    Map<String, dynamic>? data;
    // Nunca más de 30 segundos esperando: mejor decir que no ha podido que dejar a nadie colgado.
    const limite = Duration(seconds: 30);
    final reloj = Stopwatch()..start();
    if (alFrase != null && agente != null) {
      if (prefijo.isNotEmpty) alFrase(prefijo.trim());
      data = await _procesarEnVivo(texto, espera: limite, alFrase: (frase) {
        aviso?.cancel();
        enDirecto = true;
        alFrase(frase);
      });
    }
    // Si el asistente no sabe responder "en directo", se le pregunta de la forma de siempre
    // con el tiempo que quede.
    final queda = limite - reloj.elapsed;
    if (data == null && !enDirecto && queda > const Duration(seconds: 5)) {
      data = await _procesar(texto,
          agenteId: agente, conversacion: _conversacionId, espera: queda);
    }
    aviso?.cancel();
    final errorIa =
        data != null && data['response']?['response_type'] == 'error';
    if ((data == null || errorIa) && !enDirecto && !await hayInternet()) {
      // Se ha ido internet: durante 2 minutos no se espera a la IA (respuesta al momento).
      _sinIaHasta = DateTime.now().add(const Duration(minutes: 2));
      Voz.i.sinInternet = true;
      return prefijo + t('talk.sinInternet');
    }
    if (data == null &&
        !enDirecto &&
        reloj.elapsed >= limite - const Duration(seconds: 5)) {
      return t('talk.lento');
    }
    if (data != null && esAdmin) {
      // Lo que la IA ha cambiado en la casa: se puede guardar para que la próxima vez sea instantáneo.
      unawaited(_detectarAprendible(texto, antes,
          (data['response']?['speech']?['plain']?['speech'] as String?) ?? ''));
    }
    if (data == null) return enDirecto ? '' : t('talk.error');
    _conversacionId = data['conversation_id'] as String? ?? _conversacionId;
    final respuesta = data['response']?['speech']?['plain']?['speech'];
    return prefijo + ((respuesta as String?) ?? t('talk.sinRespuesta'));
  }
}

/// Quita cortesías y muletillas y pasa los verbos a la forma de orden, para que las frases
/// dichas de forma natural también las entienda el asistente de serie.
String normalizarOrden(String frase) {
  var f = ' ${frase.toLowerCase().replaceAll(RegExp(r'[¿?¡!.,;]'), ' ')} ';
  const fuera = [
    'por favor',
    'porfa',
    'porfavor',
    'oye',
    'hey',
    'auré',
    'aure',
    'venga',
    'vale',
    'me puedes',
    'me podrías',
    'me podrias',
    'puedes',
    'podrías',
    'podrias',
    'quieres',
    'quiero que',
    'necesito que',
    'haz el favor de',
    'serías tan amable de',
    'me haces el favor de',
    'ahora mismo',
    'un momento',
  ];
  for (final x in fuera) {
    f = f.replaceAll(' $x ', ' ');
  }
  const verbos = {
    'encender': 'enciende',
    'enciendas': 'enciende',
    'apagar': 'apaga',
    'apagues': 'apaga',
    'subir': 'sube',
    'subas': 'sube',
    'bajar': 'baja',
    'bajes': 'baja',
    'poner': 'pon',
    'pongas': 'pon',
    'cambiar': 'cambia',
    'cambies': 'cambia',
    'abrir': 'abre',
    'abras': 'abre',
    'cerrar': 'cierra',
    'cierres': 'cierra',
    'quitar': 'quita',
    'quites': 'quita',
    'activar': 'activa',
    'actives': 'activa',
    'desactivar': 'desactiva',
    'desactives': 'desactiva',
    'decir': 'di',
    'digas': 'di',
    'parar': 'para',
    'pares': 'para',
    'añadir': 'añade',
    'añadas': 'añade',
    'ponerme': 'pon',
    'recordar': 'recuerda',
  };
  verbos.forEach((de, a) => f = f.replaceAll(' $de ', ' $a '));
  // "enciéndeme la luz" -> "enciende la luz"
  f = f.replaceAllMapped(
      RegExp(
          r' (enciéndeme|apágame|súbeme|bájame|ponme|cámbiame|ábreme|ciérrame) '),
      (m) {
    const mapa = {
      'enciéndeme': 'enciende',
      'apágame': 'apaga',
      'súbeme': 'sube',
      'bájame': 'baja',
      'ponme': 'pon',
      'cámbiame': 'cambia',
      'ábreme': 'abre',
      'ciérrame': 'cierra',
    };
    return ' ${mapa[m.group(1)]} ';
  });
  // "enciéndela" / "apágalas" -> sin pronombre (Home Assistant no sabe a qué se refiere)
  return f.replaceAll(RegExp(r'\s+'), ' ').trim();
}

class Aprendible {
  const Aprendible(this.frase, this.entidades, this.respuesta);

  final String frase;
  final List<HaEntity> entidades;
  final String respuesta;
}

/// Respuesta completa de una tarea larga, para leerla en la app.
class Detalle {
  const Detalle(this.titulo, this.texto, this.cuando);

  final String titulo;
  final String texto;
  final DateTime cuando;
}
