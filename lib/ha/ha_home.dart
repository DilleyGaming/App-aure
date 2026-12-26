import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../costumbres.dart';
import '../i18n.dart';
import '../uso.dart';
import '../voz.dart';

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
      return Color.fromARGB(255, (c[0] as num).toInt(), (c[1] as num).toInt(), (c[2] as num).toInt());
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

enum FalloOrden { sinConexion, sesionCaducada, sinPermiso, aparato, tiempoAgotado }

class AvisoOrden {
  const AvisoOrden(this.motivo, this.texto);

  final FalloOrden motivo;
  final String texto;
}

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
    this.direcciones,
    this.token, {
    this.renovar,
    http.Client? clienteHttp,
    this.timeoutServicio = const Duration(seconds: 8),
    this.timeoutEstado = const Duration(seconds: 2),
    DateTime Function()? ahora,
  })  : _clienteHttp = clienteHttp ?? http.Client(),
        _cerrarClienteHttp = clienteHttp == null,
        _ahora = ahora ?? DateTime.now,
        baseUrl = direcciones.first;

  final List<String> direcciones;
  String baseUrl;
  String token;
  final Future<String?> Function(String base)? renovar;
  final http.Client _clienteHttp;
  final bool _cerrarClienteHttp;
  final Duration timeoutServicio;
  final Duration timeoutEstado;
  final DateTime Function() _ahora;
  DateTime? _ultimaRenovacionCorrecta;
  Future<bool>? _renovacionEnCurso;

  static const controlables = {'light', 'switch', 'cover', 'climate', 'media_player', 'fan'};

  final Map<String, HaEntity> entities = {};
  List<HaArea> areas = [];

  /// Invitados: solo ven y controlan estas estancias (null = todas).
  Set<String>? soloAreas;
  HaStatus status = HaStatus.connecting;
  String? error;

  /// Quien quiera enterarse de eventos personalizados de Home Assistant (permisos, etc.).
  final List<void Function(String tipo, Map<String, dynamic> datos)> _oyentesEvento = [];

  void escucharEventos(void Function(String tipo, Map<String, dynamic> datos) oyente) => _oyentesEvento.add(oyente);

  void dejarDeEscucharEventos(void Function(String tipo, Map<String, dynamic> datos) oyente) =>
      _oyentesEvento.remove(oyente);

  /// Última frase oída por cada estancia (según los puntos de voz del techo).
  final Map<String?, String> fraseOida = {};

  // Quién está conectado
  String? usuarioNombre;
  bool esAdmin = false;
  List<Persona> personas = [];

  final Map<String, String> _areaDirecta = {};
  final Map<String, String> _areaDispositivo = {};
  final Map<String, String> _dispositivoDe = {};

  WebSocket? _ws;
  int _siguienteId = 0;
  final Map<int, void Function(dynamic)> _pendientes = {};
  final Map<int, Completer<dynamic>> _esperas = {};
  Timer? _reintento;
  Timer? _renovacion;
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

  /// Fallo de la última orden manual, para avisarlo en cualquier pantalla.
  final avisoOrden = ValueNotifier<AvisoOrden?>(null);
  Timer? _limpiarAvisoOrden;

  void _ponerDetalle(String titulo, String texto) {
    if (texto.trim().isEmpty) return;
    detalle.value = Detalle(titulo.trim().isEmpty ? 'Auré' : titulo.trim(), texto.trim(), DateTime.now());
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
        if (RegExp(r'aur[eé]|haspeer|detalle|completo', caseSensitive: false).hasMatch('$clave $titulo') || texto.length > 400) {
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
  Future<dynamic> pedirWs(Map<String, dynamic> mensaje, {Duration espera = const Duration(seconds: 10)}) =>
      _pedir(mensaje, espera: espera);

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  /// Un archivo de Medios de la casa (con la sesión de esta persona). Null si no hay conexión.
  Future<http.Response?> traerMedio(String nombre, {String? siCambiaDesde}) async {
    try {
      return await _clienteHttp.get(Uri.parse('$baseUrl/media/local/$nombre'), headers: {
        'Authorization': 'Bearer $token',
        if (siCambiaDesde != null) 'If-Modified-Since': siCambiaDesde,
      }).timeout(const Duration(seconds: 25));
    } catch (_) {
      return null;
    }
  }

  // ---------- Conexión ----------

  Future<void> start() async {
    await _elegirDireccion();
    if (renovar != null) {
      await _renovarToken();
      // Los tokens de sesión duran 30 minutos: se renuevan antes de que caduquen.
      _renovacion = Timer.periodic(const Duration(minutes: 20), (_) => renovarSiNecesario());
    }
    await _cargarEstados();
    await _cargarNombre();
    _abrirSocket();
  }

  /// Nombre de la casa en Home Assistant (Ajustes → Sistema → General).
  String? nombreCasa;

  Future<void> _cargarNombre() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/config'), headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final n = (jsonDecode(res.body) as Map<String, dynamic>)['location_name']?.toString();
        if (n != null && n.isNotEmpty) nombreCasa = n;
      }
    } catch (_) {}
  }

  /// Prueba primero la dirección de casa y, si no responde, la de fuera.
  Future<void> _elegirDireccion() async {
    if (direcciones.length < 2) return;
    for (var i = 0; i < direcciones.length; i++) {
      final url = direcciones[i];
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
  bool get usandoFuera => direcciones.length > 1 && baseUrl != direcciones.first;

  Future<bool> _renovarToken() async {
    final enCurso = _renovacionEnCurso;
    if (enCurso != null) return enCurso;
    final tarea = _hacerRenovacionToken();
    _renovacionEnCurso = tarea;
    try {
      return await tarea;
    } finally {
      if (identical(_renovacionEnCurso, tarea)) _renovacionEnCurso = null;
    }
  }

  Future<bool> _hacerRenovacionToken() async {
    final r = renovar;
    if (r == null) return false;
    try {
      final nuevo = await r(baseUrl);
      if (nuevo != null && nuevo.isNotEmpty) {
        token = nuevo;
        _ultimaRenovacionCorrecta = _ahora();
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Al volver del segundo plano, recupera una sesión que el temporizador no pudo renovar.
  Future<bool> renovarSiNecesario() {
    if (renovar == null) return Future<bool>.value(false);
    final ultima = _ultimaRenovacionCorrecta;
    if (ultima != null && _ahora().difference(ultima) < const Duration(minutes: 20)) {
      return Future<bool>.value(true);
    }
    return _renovarToken();
  }

  Future<void> _cargarEstados({bool reintentado = false}) async {
    try {
      final res = await _clienteHttp
          .get(Uri.parse('$baseUrl/api/states'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 401) {
        if (!reintentado && await _renovarToken()) return _cargarEstados(reintentado: true);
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
    if (_cerrado) return;
    _reintento?.cancel();
    _reintento = Timer(const Duration(seconds: 5), _abrirSocket);
  }

  /// Envía un mensaje y espera la respuesta (null si falla o tarda demasiado).
  Future<dynamic> _pedir(Map<String, dynamic> mensaje, {Duration espera = const Duration(seconds: 10)}) {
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

  void _enviar(Map<String, dynamic> mensaje, [void Function(dynamic)? alResponder]) {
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
          if (msg['success'] != true) flujoR({'type': 'error', 'data': msg['error']});
          return;
        }
        final espera = _esperas.remove(msg['id']);
        if (espera != null) {
          if (!espera.isCompleted) espera.complete(msg['success'] == true ? (msg['result'] ?? true) : null);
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
          if (d is Map) _ponerDetalle((d['titulo'] ?? '').toString(), (d['texto'] ?? '').toString());
        }
        if (evento is Map && (evento['event_type'] as String? ?? '').startsWith('aure_')) {
          final datos = Map<String, dynamic>.from((evento['data'] as Map?) ?? {});
          for (final oyente in List.of(_oyentesEvento)) {
            oyente(evento['event_type'] as String, datos);
          }
          return;
        }
        if (evento is Map && evento['event_type'] == 'esphome.stt_text') {
          final datos = evento['data'];
          if (datos is Map && datos['text'] != null) {
            final dispositivo = datos['device_id']?.toString();
            fraseOida[dispositivo == null ? null : _areaDispositivo[dispositivo]] = datos['text'].toString();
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
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_permiso_solicitado'});
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_permiso_respuesta'});
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_permiso_auto'});
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_pedido'});
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_detalle'});
    _suscribirDetalles();
    for (final e in const ['aure_conectar_servicio', 'aure_servicio_conectado', 'aure_servicios']) {
      _enviar({'type': 'subscribe_events', 'event_type': e});
    }
    // Temporizadores y órdenes programadas ("en 30 minutos…"): Home Assistant avisa al terminar.
    _enviar({'type': 'subscribe_events', 'event_type': 'aure_aviso'});
    _enviar({'type': 'auth/current_user'}, (r) {
      usuarioNombre = r['name'] as String?;
      esAdmin = r['is_admin'] == true;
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
          if (soloAreas == null || soloAreas!.contains(a['area_id'])) HaArea(a['area_id'] as String, a['name'] as String),
      ];
      _avisar();
    });
    _enviar({'type': 'config/device_registry/list'}, (r) {
      _areaDispositivo.clear();
      for (final d in r as List) {
        final area = d['area_id'];
        if (area != null) _areaDispositivo[d['id'] as String] = area as String;
      }
      _avisar();
    });
    _enviar({'type': 'config/entity_registry/list'}, (r) {
      _areaDirecta.clear();
      _dispositivoDe.clear();
      for (final e in r as List) {
        final id = e['entity_id'] as String;
        if (e['area_id'] != null) _areaDirecta[id] = e['area_id'] as String;
        if (e['device_id'] != null) _dispositivoDe[id] = e['device_id'] as String;
      }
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
    _limpiarAvisoOrden?.cancel();
    _ws?.close();
    avisoOrden.dispose();
    if (_cerrarClienteHttp) _clienteHttp.close();
    super.dispose();
  }

  // ---------- Consultas ----------

  String? areaOf(String entityId) => _areaDirecta[entityId] ?? _areaDispositivo[_dispositivoDe[entityId]];

  String? areaName(String? areaId) {
    if (areaId == null) return null;
    for (final a in areas) {
      if (a.id == areaId) return a.name;
    }
    return null;
  }

  List<HaEntity> get devices {
    final lista = entities.values
        .where((e) => controlables.contains(e.domain) && e.state != 'unavailable')
        .where((e) => soloAreas == null || soloAreas!.contains(areaOf(e.id)))
        .toList();
    lista.sort((a, b) => a.name.compareTo(b.name));
    return lista;
  }

  /// Aparatos de una estancia. Una misma tele puede aparecer varias veces en la casa (Chromecast, DLNA,
  /// música…): se enseña una sola, la que sabe de verdad si está encendida.
  List<HaEntity> inArea(String? areaId) {
    final lista = devices.where((e) => areaOf(e.id) == areaId).toList();
    lista.removeWhere((e) {
      final mando = mandoDe(e.id);
      if (mando == null) return false;
      final buena = teleDelMando(entities[mando]!);
      return buena != null && buena.id != e.id && mandoDe(buena.id) == mando;
    });
    return lista;
  }

  /// Puntos de voz de una estancia (satélites de voz de Home Assistant).
  List<HaEntity> satelitesEn(String? areaId) => entities.values
      .where((e) => e.domain == 'assist_satellite' && (areaId == null || areaOf(e.id) == areaId))
      .toList();

  /// Palabras de activación de un punto de voz: (disponibles como (id, nombre), activas, máximo).
  Future<(List<(String, String)>, List<String>, int)?> palabrasActivacion(String satelite) async {
    final r = await _pedir({'type': 'assist_satellite/get_configuration', 'entity_id': satelite});
    if (r is! Map) return null;
    final disponibles = <(String, String)>[
      for (final w in (r['available_wake_words'] as List? ?? const []))
        if (w is Map && w['id'] != null) (w['id'].toString(), (w['wake_word'] ?? w['id']).toString()),
    ];
    final activas = [for (final w in (r['active_wake_words'] as List? ?? const [])) w.toString()];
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
      if (prioridad.indexOf(e.state) > prioridad.indexOf(mejor)) mejor = e.state;
    }
    return mejor;
  }

  List<HaEntity> get lights => devices.where((e) => e.domain == 'light').toList();

  List<HaEntity> get scenes => entities.values.where((e) => e.domain == 'scene').toList();

  /// Los grupos no se cuentan: ya se cuentan sus focos.
  int get lightsOn => lights.where((e) => e.isOn && e.attributes['entity_id'] is! List).length;

  int get playing => devices.where((e) => e.domain == 'media_player' && e.state == 'playing').length;

  static final _noEsDentro = RegExp(r'piscina|pool|spa\b|jacuzzi|hidromasaje|agua|water|bodega|wine|cellar|sauna|acs|termo');

  double? get insideTemp {
    for (final e in devices) {
      final temp = e.attributes['current_temperature'];
      // El agua de la piscina o la bodega no son la temperatura de la casa.
      if (e.domain == 'climate' && temp is num && !_noEsDentro.hasMatch('${e.id} ${e.name}'.toLowerCase())) return temp.toDouble();
    }
    return null;
  }

  HaEntity? get tiempo {
    for (final e in entities.values) {
      if (e.domain == 'weather') return e;
    }
    return null;
  }

  static const _puertas = {'garage', 'gate', 'door'};

  int get persianasAbiertas =>
      devices.where((e) => e.domain == 'cover' && e.state == 'open' && !_puertas.contains(e.attributes['device_class'])).length;

  /// Garaje, portón o puertas que se han quedado abiertos.
  List<HaEntity> get accesosAbiertos => devices
      .where((e) => (e.domain == 'cover' && e.state == 'open' && _puertas.contains(e.attributes['device_class'])) || (e.domain == 'lock' && e.state == 'unlocked'))
      .toList();

  /// Eventos de hoy de todos los calendarios de la casa.
  Future<List<Evento>> eventosHoy() async {
    final ahora = DateTime.now();
    final inicio = DateTime(ahora.year, ahora.month, ahora.day);
    final fin = inicio.add(const Duration(days: 1));
    final eventos = <Evento>[];
    for (final id in entities.keys.where((k) => k.startsWith('calendar.'))) {
      try {
        final uri = Uri.parse('$baseUrl/api/calendars/$id').replace(queryParameters: {
          'start': inicio.toUtc().toIso8601String(),
          'end': fin.toUtc().toIso8601String(),
        });
        final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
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

  static bool esAccionSensible(String domain, Map<String, dynamic> data) {
    if ({'lock', 'cover', 'alarm_control_panel'}.contains(domain)) return true;
    final objetivo = data['entity_id'].toString().toLowerCase();
    return RegExp(r'puerta|door|garaje|garage|port[oó]n|cerradura|lock|alarma|alarm').hasMatch(objetivo);
  }

  List<String> _idsObjetivo(dynamic objetivo) {
    if (objetivo is String && objetivo.isNotEmpty) return [objetivo];
    if (objetivo is List) return objetivo.whereType<String>().where((id) => id.isNotEmpty).toList();
    return const [];
  }

  String _accionOrden(String servicio) => t('orden.${_claveAccionOrden(servicio)}');

  String _claveAccionOrden(String servicio) => switch (servicio) {
        'turn_on' => 'encender',
        'turn_off' => 'apagar',
        'open_cover' || 'open' => 'abrir',
        'close_cover' || 'close' => 'cerrar',
        'lock' => 'bloquear',
        'unlock' => 'desbloquear',
        _ => 'controlar',
      };

  String _aparatoOrden(dynamic objetivo) {
    final ids = _idsObjetivo(objetivo);
    if (ids.length > 1) return t('orden.varios');
    if (ids.isEmpty) return t('orden.aparato');
    final e = entities[ids.single];
    if (e == null) return t('orden.aparato');
    return '"${e.name}"';
  }

  String _textoFallo(FalloOrden motivo, String servicio, dynamic objetivo) {
    if (motivo == FalloOrden.sesionCaducada) return t('orden.sesionCaducada');
    if (motivo == FalloOrden.tiempoAgotado) {
      var accion = _claveAccionOrden(servicio);
      if (!{'encender', 'apagar', 'abrir', 'cerrar'}.contains(accion)) accion = 'controlar';
      return t('orden.tiempoAgotado.$accion');
    }
    final clave = switch (motivo) {
      FalloOrden.sinConexion => 'orden.sinConexion',
      FalloOrden.sinPermiso => 'orden.sinPermiso',
      FalloOrden.aparato => 'orden.fallo',
      FalloOrden.sesionCaducada || FalloOrden.tiempoAgotado => throw StateError('tratado arriba'),
    };
    return t(clave, {'accion': _accionOrden(servicio), 'aparato': _aparatoOrden(objetivo)});
  }

  void _publicarFallo(FalloOrden motivo, String servicio, dynamic objetivo) {
    if (_cerrado) return;
    _limpiarAvisoOrden?.cancel();
    avisoOrden.value = AvisoOrden(motivo, _textoFallo(motivo, servicio, objetivo));
    _limpiarAvisoOrden = Timer(const Duration(seconds: 6), () {
      if (!_cerrado) avisoOrden.value = null;
    });
  }

  void _restaurarRespaldo(Map<String, HaEntity>? respaldo) {
    if (respaldo == null) return;
    entities.addAll(respaldo);
    _avisar();
  }

  Future<Map<String, HaEntity>> _releerEstadoReal(dynamic objetivo) async {
    final leidas = <String, HaEntity>{};
    final lecturas = _idsObjetivo(objetivo).map((id) async {
      try {
        final respuesta = await _clienteHttp
            .get(Uri.parse('$baseUrl/api/states/$id'), headers: _headers)
            .timeout(timeoutEstado);
        if (!_cerrado && respuesta.statusCode == 200) {
          _guardar(Map<String, dynamic>.from(jsonDecode(respuesta.body) as Map));
          final entidad = entities[id];
          if (entidad != null) leidas[id] = entidad;
        }
      } catch (_) {
        // La ausencia de una lectura válida queda representada como estado desconocido.
      }
    });
    try {
      await Future.wait(lecturas).timeout(timeoutEstado);
    } catch (_) {}
    _avisar();
    return leidas;
  }

  bool _coincideConOrden(
    String servicio,
    Map<String, dynamic> datos,
    Map<String, HaEntity> leidas,
  ) {
    final ids = _idsObjetivo(datos['entity_id']);
    if (ids.isEmpty || ids.any((id) => !leidas.containsKey(id))) return false;
    final estadoEsperado = switch (servicio) {
      'turn_on' => 'on',
      'turn_off' => 'off',
      'open_cover' || 'open' => 'open',
      'close_cover' || 'close' => 'closed',
      'lock' => 'locked',
      'unlock' => 'unlocked',
      'alarm_disarm' => 'disarmed',
      'alarm_arm_home' => 'armed_home',
      'alarm_arm_away' => 'armed_away',
      'alarm_arm_night' => 'armed_night',
      _ => null,
    };
    if (estadoEsperado == null || ids.any((id) => leidas[id]!.state != estadoEsperado)) return false;

    final brilloPorcentaje = datos['brightness_pct'];
    final brilloDirecto = datos['brightness'];
    if (servicio == 'turn_on' && (brilloPorcentaje is num || brilloDirecto is num)) {
      final esperado = brilloDirecto is num ? brilloDirecto.toDouble() : brilloPorcentaje * 255 / 100;
      return ids.every((id) {
        final real = leidas[id]!.attributes['brightness'];
        return real is num && (real.toDouble() - esperado).abs() <= 3;
      });
    }
    return true;
  }

  Future<bool> service(
    String domain,
    String service,
    Map<String, dynamic> data, {
    Map<String, HaEntity>? estadoAnterior,
  }) async {
    if ({'turn_on', 'turn_off', 'toggle'}.contains(service) && {'media_player', 'homeassistant'}.contains(domain)) {
      final pedido = data['entity_id'];
      final mando = pedido is String ? mandoDe(pedido) : null;
      if (mando != null) return this.service('remote', service, {'entity_id': mando}, estadoAnterior: estadoAnterior);
    }
    final objetivo = data['entity_id'];
    if (objetivo is String) Uso.i.anotar(objetivo);

    Future<http.Response> enviar() => _clienteHttp
        .post(
          Uri.parse('$baseUrl/api/services/$domain/$service'),
          headers: _headers,
          body: jsonEncode(data),
        )
        .timeout(timeoutServicio);

    FalloOrden? fallo;
    try {
      final tokenUsado = token;
      var respuesta = await enviar();
      if (respuesta.statusCode == 401) {
        final sesionRecuperada = token != tokenUsado || await _renovarToken();
        if (sesionRecuperada) respuesta = await enviar();
        if (respuesta.statusCode == 401) fallo = FalloOrden.sesionCaducada;
      }
      if (fallo == null && (respuesta.statusCode == 200 || respuesta.statusCode == 201)) {
        if (_ws == null) await _cargarEstados();
        return true;
      }
      fallo ??= respuesta.statusCode == 403 ? FalloOrden.sinPermiso : FalloOrden.aparato;
    } on TimeoutException {
      fallo = FalloOrden.tiempoAgotado;
    } on SocketException {
      fallo = FalloOrden.sinConexion;
    } on http.ClientException {
      fallo = FalloOrden.sinConexion;
    } catch (_) {
      fallo = FalloOrden.aparato;
    }

    _restaurarRespaldo(estadoAnterior);
    if (fallo == FalloOrden.tiempoAgotado) {
      final leidas = await _releerEstadoReal(objetivo);
      if (_coincideConOrden(service, data, leidas)) return true;
      _publicarFallo(fallo, service, objetivo);
      return false;
    }
    _publicarFallo(fallo, service, objetivo);
    await _releerEstadoReal(objetivo);
    return false;
  }

  /// Solo el mando multimedia conserva el envío inmediato por WebSocket. Para una acción
  /// sensible, el Future no termina hasta conocer el resultado HTTP y publicar cualquier fallo.
  Future<bool> ya(String domain, String service, Map<String, dynamic> data) async {
    if (esAccionSensible(domain, data)) return this.service(domain, service, data);
    final objetivo = data['entity_id'];
    if (objetivo is String) Uso.i.anotar(objetivo);
    if (_ws == null) return this.service(domain, service, data);
    _enviar({'type': 'call_service', 'domain': domain, 'service': service, 'service_data': data});
    return true;
  }

  /// El mando de la tele (Android TV / Google TV), si la casa tiene uno.
  HaEntity? get mandoTele {
    HaEntity? mejor;
    for (final e in entities.values) {
      if (e.domain != 'remote' || e.state == 'unavailable') continue;
      if (soloAreas != null && !soloAreas!.contains(areaOf(e.id))) continue;
      if (mejor == null || e.attributes.containsKey('current_activity')) mejor = e;
    }
    return mejor;
  }

  /// El mando que enciende y apaga ese reproductor, si es una tele que lo tiene.
  /// Encender una tele por Chromecast abre la pantalla azul de Home Assistant en vez de encenderla.
  String? mandoDe(String id) {
    if (!id.startsWith('media_player.')) return null;
    final nombre = id.split('.').last;
    for (final e in entities.values) {
      if (e.domain != 'remote' || e.state == 'unavailable') continue;
      if (nombre == e.id.split('.').last || nombre.startsWith('${e.id.split('.').last}_')) return e.id;
    }
    return null;
  }

  /// La tele que va con ese mando (la misma, vista como reproductor).
  HaEntity? teleDelMando(HaEntity mando) {
    final base = mando.id.split('.').last;
    final candidatos = entities.values.where((e) => e.domain == 'media_player' && e.state != 'unavailable').toList();
    // La del mismo aparato que el mando es la buena.
    final aparato = _dispositivoDe[mando.id];
    if (aparato != null) {
      for (final e in candidatos) {
        if (_dispositivoDe[e.id] == aparato) return e;
      }
    }
    for (final e in candidatos) {
      if (e.id.split('.').last.startsWith(base) && !e.name.contains('(Cast)') && e.id != 'media_player.$base') return e;
    }
    for (final e in candidatos) {
      if (e.id.split('.').last.startsWith(base) && !e.name.contains('(Cast)')) return e;
    }
    return candidatos.where((e) => !e.name.contains('(Cast)')).firstOrNull;
  }

  /// Lo que está sonando o viéndose en esa tele por Cast (título, portada), si lo hay.
  HaEntity? castDelMando(HaEntity mando) {
    final base = mando.id.split('.').last;
    for (final e in entities.values) {
      if (e.domain == 'media_player' && e.id.split('.').last.startsWith(base) && e.name.contains('(Cast)')) return e;
    }
    return null;
  }

  /// Pide algo a la casa y devuelve la respuesta de la acción (previsión del tiempo, agenda…).
  Future<Map<String, dynamic>?> accionConRespuesta(String domain, String service,
      {Map<String, dynamic> datos = const {}, Map<String, dynamic>? objetivo}) async {
    final r = await _pedir({
      'type': 'call_service',
      'domain': domain,
      'service': service,
      'service_data': datos,
      if (objetivo != null) 'target': objetivo,
      'return_response': true,
    });
    if (r is Map && r['response'] is Map) return Map<String, dynamic>.from(r['response'] as Map);
    return null;
  }

  /// Enciende o apaga, actualizando la pantalla al instante.
  Future<void> toggle(HaEntity e) async {
    final estabaEncendido = e.isOn;
    entities[e.id] = e.withState(estabaEncendido ? 'off' : 'on');
    _avisar();
    final dominio = {'light', 'switch', 'fan'}.contains(e.domain) ? e.domain : 'homeassistant';
    await service(
      dominio,
      estabaEncendido ? 'turn_off' : 'turn_on',
      {'entity_id': e.id},
      estadoAnterior: {e.id: e},
    );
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
      await service('light', 'turn_on', {'entity_id': ids, 'brightness_pct': brillo});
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
      await service('light', 'turn_on', {'entity_id': sinTono, 'brightness_pct': brillo});
    }
  }

  /// Pone a una temperatura todos los climatizadores que lo permiten.
  Future<void> climaA(double temperatura) async {
    final ids = idsOf('climate', (e) => e.attributes['temperature'] is num);
    if (ids.isEmpty) return;
    await service('climate', 'set_temperature', {'entity_id': ids, 'temperature': temperatura});
  }

  /// Guarda una escena en Home Assistant. Devuelve un error o null si ha ido bien.
  Future<String?> guardarEscena(String nombre, String icono, Map<String, Map<String, dynamic>> entidades) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/config/scene/config/$id'),
            headers: _headers,
            body: jsonEncode({'id': id, 'name': nombre, 'icon': icono, 'entities': entidades}),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 401 || res.statusCode == 403) return t('editor.sinPermiso');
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
          .delete(Uri.parse('$baseUrl/api/config/scene/config/$id'), headers: _headers)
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

  /// Configuración de un script de la casa, o null si no existe.
  Future<Map<String, dynamic>?> leerScript(String id) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/config/script/config/$id'), headers: _headers)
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
          .get(Uri.parse('$baseUrl/api/config/script/config/$id'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> guardarScript(String id, Map<String, dynamic> config) async {
    try {
      final res = await http
          .post(Uri.parse('$baseUrl/api/config/script/config/$id'), headers: _headers, body: jsonEncode(config))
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
          .get(Uri.parse('$baseUrl/api/config/automation/config/$id'), headers: _headers)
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
          .get(Uri.parse('$baseUrl/api/config/automation/config/$id'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Guarda una automatización. Devuelve un error o null si ha ido bien.
  Future<String?> guardarAutomatizacion(String id, Map<String, dynamic> config) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/config/automation/config/$id'),
            headers: _headers,
            body: jsonEncode({'id': id, ...config}),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 401 || res.statusCode == 403) return t('editor.sinPermiso');
      if (res.statusCode != 200) return t('auto.error');
      return null;
    } catch (_) {
      return t('auto.error');
    }
  }

  Future<bool> borrarAutomatizacion(String id) async {
    try {
      final res = await http
          .delete(Uri.parse('$baseUrl/api/config/automation/config/$id'), headers: _headers)
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  List<String> get personasEntidades => entities.keys.where((k) => k.startsWith('person.')).toList();

  /// Llegada automática: al llegar alguien y ser de noche, la casa enciende la bienvenida.
  Future<String?> activarLlegada({required double brillo, required double temperatura}) async {
    final quienes = personasEntidades;
    if (quienes.isEmpty) return t('auto.sinPersonas');
    final luces = idsOf('light');
    final climas = idsOf('climate', (e) => e.attributes['temperature'] is num);
    return guardarAutomatizacion('aure_llegada', {
      'alias': 'Auré · Bienvenida al llegar',
      'description': 'Enciende la casa cuando llega alguien y ya es de noche. Creada por la app Auré.',
      'triggers': [
        {'trigger': 'state', 'entity_id': quienes, 'to': 'home'},
      ],
      'conditions': [
        {
          'condition': 'or',
          'conditions': [
            {'condition': 'sun', 'after': 'sunset', 'after_offset': '-00:30:00'},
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
                {'action': 'light.turn_off', 'target': {'entity_id': luces}},
              ],
            },
            {
              'conditions': [
                {'condition': 'trigger', 'id': 'simular'},
                {'condition': 'sun', 'after': 'sunset', 'after_offset': '-00:20:00'},
                {'condition': 'time', 'before': '23:30:00'},
              ],
              'sequence': [
                {
                  'delay': {'minutes': '{{ range(0, 10) | random }}'},
                },
                {
                  'action': 'light.toggle',
                  'target': {'entity_id': '{{ ${jsonEncode(luces)} | random }}'},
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
      if (e.domain == 'binary_sensor' && aberturas.contains(e.attributes['device_class']) && e.state == 'on') {
        abiertos.add(e.name);
      }
      if (e.domain == 'lock' && e.state == 'unlocked') abiertos.add(e.name);
      if (e.domain == 'cover' && e.attributes['device_class'] == 'garage' && e.state == 'open') abiertos.add(e.name);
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

  List<HaEntity> get altavoces => devices.where((e) => e.domain == 'media_player').toList();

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
    const importan = {...controlables, 'sensor', 'binary_sensor', 'camera', 'assist_satellite', 'lock', 'alarm_control_panel'};
    return entities.values.where((e) => e.state == 'unavailable' && importan.contains(e.domain)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Foto actual de una cámara.
  Future<Uint8List?> fotoCamara(String id) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/camera_proxy/$id'), headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) return res.bodyBytes;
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
    final entrada = RegExp(r'puerta|door|entrada|front|timbre|bell|porch|calle|street', caseSensitive: false);
    for (final c in todas) {
      if (entrada.hasMatch(c.id) || entrada.hasMatch(c.name)) return c;
    }
    return todas.first;
  }

  /// Lo que ha pasado en casa desde [desde] (registro de Home Assistant).
  Future<List<Map<String, dynamic>>> historial(DateTime desde) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/logbook/${desde.toUtc().toIso8601String()}'), headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return [];
      return [for (final e in jsonDecode(res.body) as List) Map<String, dynamic>.from(e as Map)];
    } catch (_) {
      return [];
    }
  }

  // ---------- Modo instalador ----------

  /// Hace que las luces de una estancia parpadeen para saber cuáles son.
  Future<void> parpadear(String? areaId) async {
    final luces = [for (final e in inArea(areaId)) if (e.domain == 'light') e.id];
    if (luces.isEmpty) return;
    await service('light', 'turn_on', {'entity_id': luces, 'flash': 'short'});
  }

  /// Habla por los altavoces de los puntos de voz de una estancia.
  Future<void> probarVoz(String? areaId, String mensaje) async {
    final micros = [for (final e in satelitesEn(areaId)) e.id];
    if (micros.isEmpty) return;
    await service('assist_satellite', 'announce', {'entity_id': micros, 'message': mensaje});
  }

  /// Saludo en voz alta al llegar cada persona (por los altavoces de los puntos de voz).
  Future<String?> activarSaludoLlegada() async {
    final quienes = personasEntidades;
    if (quienes.isEmpty) return t('auto.sinPersonas');
    final micros = [for (final e in satelitesEn(null)) e.id];
    if (micros.isEmpty) return t('auto.sinMicros');
    return guardarAutomatizacion('aure_saludo', {
      'alias': 'Auré · Saludar al llegar',
      'description': 'Auré saluda por su nombre a cada persona que llega a casa. Creada por la app Auré.',
      'triggers': [
        {'trigger': 'state', 'entity_id': quienes, 'from': 'not_home', 'to': 'home'},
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
          'data': {'text': orden, 'language': I18n.i.codigo, if (agente != null) 'agent_id': agente},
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

  static const _dominiosAprendibles = {'light', 'switch', 'fan', 'cover', 'climate', 'media_player', 'input_boolean'};

  Map<String, String> _fotoControlables() => {
        for (final e in entities.values)
          if (_dominiosAprendibles.contains(e.domain)) e.id: jsonEncode([e.state, e.attributes['brightness'], e.attributes['rgb_color'], e.attributes['color_temp_kelvin'], e.attributes['current_position'], e.attributes['temperature']]),
      };

  Future<void> _detectarAprendible(String frase, Map<String, String> antes, String respuesta) async {
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    final despues = _fotoControlables();
    final cambiadas = [
      for (final id in despues.keys)
        if (antes[id] != null && antes[id] != despues[id] && entities[id] != null) entities[id]!,
    ];
    if (cambiadas.isEmpty || cambiadas.length > 12) return;
    // Poner música, vídeos o apps no se puede repetir copiando cómo quedó la casa
    // (solo se vería "tele encendida"): eso no se ofrece como atajo.
    final f = '$frase $respuesta'.toLowerCase();
    if (RegExp(r'canci[óo]n|m[úu]sica|v[íi]deo|youtube|spotify|netflix|reproduc|playlist|disco|serie|pel[íi]cula|episodio|cap[íi]tulo').hasMatch(f)) return;
    if (cambiadas.every((e) => e.domain == 'media_player' || e.domain == 'remote')) return;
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
            acciones.add({'action': 'light.turn_off', 'target': {'entity_id': e.id}});
          } else {
            final modo = at['color_mode']?.toString();
            acciones.add({
              'action': 'light.turn_on',
              'target': {'entity_id': e.id},
              'data': {
                if (at['brightness'] is num) 'brightness': at['brightness'],
                if (modo == 'color_temp' && at['color_temp_kelvin'] is num) 'color_temp_kelvin': at['color_temp_kelvin'],
                if (modo != 'color_temp' && modo != 'brightness' && modo != 'onoff' && at['rgb_color'] is List) 'rgb_color': at['rgb_color'],
              },
            });
          }
        case 'cover':
          if (at['current_position'] is num) {
            acciones.add({'action': 'cover.set_cover_position', 'target': {'entity_id': e.id}, 'data': {'position': at['current_position']}});
          } else {
            acciones.add({'action': e.state == 'closed' ? 'cover.close_cover' : 'cover.open_cover', 'target': {'entity_id': e.id}});
          }
        case 'climate':
          acciones.add({'action': 'climate.set_hvac_mode', 'target': {'entity_id': e.id}, 'data': {'hvac_mode': e.state}});
          if (at['temperature'] is num) {
            acciones.add({'action': 'climate.set_temperature', 'target': {'entity_id': e.id}, 'data': {'temperature': at['temperature']}});
          }
        default:
          final encendido = e.state == 'on' || e.state == 'playing' || e.state == 'idle' || e.state == 'paused';
          acciones.add({'action': '${e.domain}.turn_${encendido ? 'on' : 'off'}', 'target': {'entity_id': e.id}});
      }
    }
    for (final ac in acciones) {
      ac['continue_on_error'] = true;
    }
    final frase = a.frase.toLowerCase().replaceAll(RegExp(r'[¿?¡!.,]'), '').trim();
    final normal = normalizarOrden(a.frase);
    return guardarAutomatizacion('aure_atajo_${DateTime.now().millisecondsSinceEpoch}', {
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
        {'set_conversation_response': a.respuesta.trim().isEmpty ? t('talk.hecho') : a.respuesta.trim()},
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
  Future<String?> crearAtajo({required List<String> frases, required List<String> ordenes, String respuesta = ''}) {
    final id = 'aure_atajo_${DateTime.now().millisecondsSinceEpoch}';
    final limpias = frases.map((f) => f.toLowerCase().replaceAll(RegExp(r'[¿?¡!.,]'), '').trim()).where((f) => f.isNotEmpty).toList();
    return guardarAutomatizacion(id, {
      'alias': 'Auré · Atajo · ${frases.first}',
      'description': 'Atajo de voz creado desde la app de Auré.',
      'mode': 'parallel',
      'triggers': [
        {
          'trigger': 'conversation',
          'command': [for (final f in limpias) ...[f, '[oye] [auré|aure] $f [por favor]']],
        },
      ],
      'conditions': [],
      'actions': [
        for (final orden in ordenes) ...[
          {
            'action': 'conversation.process',
            'data': {'text': orden, 'language': I18n.i.codigo, 'agent_id': 'conversation.home_assistant'},
            'response_variable': 'r',
            'continue_on_error': true,
          },
          {
            'if': [
              {
                'condition': 'template',
                'value_template': "{{ r is not defined or r.response is not defined or r.response.response_type == 'error' }}",
              },
            ],
            'then': [
              {
                'action': 'conversation.process',
                'data': {'text': orden, 'language': I18n.i.codigo, if (agente != null) 'agent_id': agente},
                'continue_on_error': true,
              },
            ],
          },
        ],
        {'set_conversation_response': respuesta.isEmpty ? t('talk.hecho') : respuesta},
      ],
    });
  }

  // ---------- Invitados (usuarios de Home Assistant que caducan) ----------

  static const _prefijoInvitado = 'Invitado · ';

  /// Invitados creados por Auré: (id de usuario, nombre, hasta cuándo).
  Future<List<(String, String, DateTime?)>> invitados() async {
    final r = await _pedir({'type': 'config/auth/list'});
    if (r is! List) return [];
    final lista = <(String, String, DateTime?)>[];
    for (final u in r) {
      if (u is! Map) continue;
      final nombre = (u['name'] ?? '').toString();
      if (!nombre.startsWith(_prefijoInvitado)) continue;
      final partes = nombre.substring(_prefijoInvitado.length).split(' · ');
      final hasta = partes.length > 1 ? DateTime.tryParse(partes.last) : null;
      lista.add((u['id'].toString(), partes.first, hasta));
    }
    return lista;
  }

  /// Crea un usuario de invitado. Devuelve (usuario, contraseña) o null si falla.
  Future<(String, String)?> crearInvitado(String nombre, DateTime hasta, {bool soloEnCasa = false}) async {
    final fecha = hasta.toIso8601String().substring(0, 16);
    final creado = await _pedir({
      'type': 'config/auth/create',
      'name': '$_prefijoInvitado$nombre · $fecha',
      'group_ids': ['system-users'],
      'local_only': soloEnCasa,
    });
    if (creado is! Map || creado['user'] is! Map) return null;
    final id = (creado['user'] as Map)['id'].toString();
    final azar = math.Random.secure();
    const letras = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    String aleatorio(int n) => List.generate(n, (_) => letras[azar.nextInt(letras.length)]).join();
    final usuario = 'invitado_${aleatorio(6).toLowerCase()}';
    final clave = aleatorio(20);
    final credencial = await _pedir({
      'type': 'config/auth_provider/homeassistant/create',
      'user_id': id,
      'username': usuario,
      'password': clave,
    });
    if (credencial == null) {
      await borrarUsuario(id);
      return null;
    }
    return (usuario, clave);
  }

  Future<bool> borrarUsuario(String id) async {
    final r = await _pedir({'type': 'config/auth/delete', 'user_id': id});
    return r != null;
  }

  /// Borra los invitados cuyo acceso ya ha caducado (lo hace la app del propietario).
  Future<void> limpiarInvitados() async {
    if (!esAdmin) return;
    final ahora = DateTime.now();
    for (final inv in await invitados()) {
      final hasta = inv.$3;
      if (hasta != null && hasta.isBefore(ahora)) await borrarUsuario(inv.$1);
    }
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
        agente = (motor == null || motor.isEmpty || motor == 'homeassistant' || motor == 'conversation.home_assistant')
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
  Future<Map<String, dynamic>?> _procesar(String texto, {String? agenteId, String? conversacion, required Duration espera}) async {
    final cuerpo = <String, dynamic>{
      'text': texto,
      'language': I18n.i.codigo,
      if (agenteId != null) 'agent_id': agenteId,
      if (conversacion != null) 'conversation_id': conversacion,
    };
    if (_ws != null) {
      final r = await _pedir({'type': 'conversation/process', ...cuerpo}, espera: espera);
      return r is Map ? Map<String, dynamic>.from(r) : null;
    }
    try {
      final res = await http
          .post(Uri.parse('$baseUrl/api/conversation/process'), headers: _headers, body: jsonEncode(cuerpo))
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
    final data = await _procesar(texto, agenteId: 'conversation.home_assistant', espera: const Duration(seconds: 20));
    final respuesta = data?['response'];
    if (respuesta is! Map || respuesta['response_type'] == 'error') return null;
    final voz = (respuesta['speech']?['plain']?['speech'] as String?)?.trim() ?? '';
    final exitos = respuesta['data']?['success'];
    if (exitos is List) {
      final ids = [
        for (final x in exitos)
          if (x is Map && x['type'] == 'entity' && x['id'] is String) x['id'] as String,
      ];
      if (ids.isNotEmpty) {
        _ultimasEntidades = ids;
        ids.forEach(Uso.i.anotar);
      }
    }
    _ultimaOrden = texto;
    _ultimaVez = DateTime.now();
    final accion = respuesta['response_type'] == 'action_done' && voz.length <= 40 && !voz.endsWith('?');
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
    final f = texto.toLowerCase().replaceAll(RegExp(r'[¿?¡!.,;]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()
        .replaceAll(RegExp(r'^(aur[eé] |oye )'), '').replaceAll(RegExp(r' por favor$'), '');
    final vez = _ultimaVez;
    if (vez == null || DateTime.now().difference(vez) > const Duration(minutes: 5)) return null;
    final orden = _ultimaOrden;
    if (orden != null && RegExp(r'^(otra vez|repite|rep[íi]telo|hazlo otra vez|lo mismo|de nuevo)$').hasMatch(f)) {
      return _intentoLocal(orden);
    }
    // "y la del salón también" → la misma orden en otro sitio.
    final otro = RegExp(r'^y (?:en )?(?:la|el|las|los)? ?((?:de|del|en) .+?)(?: tambi[ée]n)?$').firstMatch(f);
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
    if (RegExp(r'^(enci[ée]ndel[ao]s?|ponl[ao]s?|enci[ée]ndel[ao]s? otra vez|vuelve a encenderl[ao]s?)$').hasMatch(f)) {
      accion = 'on';
    } else if (RegExp(r'^(ap[áa]gal[ao]s?|qu[íi]tal[ao]s?|ap[áa]gal[ao]s? ya)$').hasMatch(f)) {
      accion = 'off';
    } else if (RegExp(r'^(s[úu]bel[ao]s?|s[úu]bel[ao]s? (un poco|m[áa]s)|m[áa]s|m[áa]s (alta|alto|fuerte|luz|brillo|arriba)|un poco m[áa]s|sube un poco|sube m[áa]s)$').hasMatch(f)) {
      accion = 'mas';
    } else if (RegExp(r'^(b[áa]jal[ao]s?|b[áa]jal[ao]s? (un poco|m[áa]s)|menos|menos (luz|brillo|volumen)|m[áa]s (baja|bajo|flojo|floja|suave)|un poco menos|baja un poco|baja m[áa]s)$').hasMatch(f)) {
      accion = 'menos';
    }
    if (accion == null) return null;
    for (final id in ids) {
      final dominio = id.split('.').first;
      final e = entities[id]!;
      Future<void> s(String servicio, [Map<String, dynamic> extra = const {}]) =>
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
          if (actual != null) await s('set_temperature', {'temperature': actual + (accion == 'mas' ? 1 : -1)});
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
        .split(RegExp(r'\s*,\s*|\s+y luego\s+|\s+y despu[ée]s\s+|\s+luego\s+|\s+y\s+', caseSensitive: false))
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
      {required void Function(String frase) alFrase, required Duration espera}) async {
    final ws = _ws;
    final pipeline = _pipeline;
    if (ws == null || pipeline == null) return null;
    final id = ++_siguienteId;
    final hecho = Completer<Map<String, dynamic>?>();
    var pendiente = '';
    var haHablado = false;
    void soltar({bool todo = false}) {
      while (true) {
        final m = RegExp(r'^(.+?[.!?…:])\s+', dotAll: true).firstMatch(pendiente);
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
          if (delta['role'] == 'assistant' && pendiente.trim().isNotEmpty) soltar(todo: true);
          final trozo = delta['content'];
          if (trozo is String && trozo.isNotEmpty) {
            pendiente += trozo;
            soltar();
          }
        }
      } else if (tipo == 'intent-end') {
        soltar(todo: true);
        final salida = datos is Map ? datos['intent_output'] : null;
        if (!hecho.isCompleted) hecho.complete(salida is Map ? Map<String, dynamic>.from(salida) : null);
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
      await Future.any([hecho.future, Future<void>.delayed(queda > const Duration(seconds: 1) ? const Duration(seconds: 1) : queda)]);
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
      final r = await InternetAddress.lookup('one.one.one.one').timeout(const Duration(milliseconds: 1500));
      return r.isNotEmpty && r.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<String> talk(String texto, {void Function()? alPensar, void Function(String frase)? alFrase}) async {
    ultimoAprendible = null;
    ultimaFueAccion = false;
    _marcarQuienHabla();
    await _refrescarAgente();
    final contexto = await _resolverContexto(texto);
    if (contexto != null) return contexto;
    final limpio = texto.toLowerCase().replaceAll(RegExp(r'[¿?¡!.,]'), '').trim();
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
          return hechas.length > 2 ? t('talk.hechoVarias', {'n': '${hechas.length}'}) : hechas.join(' ');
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
    final aprende = RegExp(r'^(?:oye\s+)?(?:aur[eé]\s*,?\s*)?(?:apr[eé]ndete|aprende)\s+que\s+cuando\s+(?:te\s+)?diga\s+(.+?)\s*,?\s+(?:haz|hagas|es|significa|quiero decir|tienes que)\s+(.+)$', caseSensitive: false)
        .firstMatch(texto.trim().replaceAll(RegExp(r'[¿?¡!.]'), ''));
    if (aprende != null && esAdmin) {
      final frase = aprende.group(1)!.replaceAll(RegExp(r'^[«"]|[»"]$'), '').trim();
      final orden = aprende.group(2)!.trim();
      final error = await crearAtajo(frases: [frase], ordenes: orden.split(RegExp(r'\s+y (?:luego|después|despues)\s+')));
      return error ?? 'Aprendido. Cuando digas «$frase», haré: $orden.';
    }
    final antes = _fotoControlables();
    // Una IA grande puede tardar más que el asistente de serie.
    final aviso = alPensar == null ? null : Timer(const Duration(milliseconds: 700), alPensar);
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
      data = await _procesar(texto, agenteId: agente, conversacion: _conversacionId, espera: queda);
    }
    aviso?.cancel();
    final errorIa = data != null && data['response']?['response_type'] == 'error';
    if ((data == null || errorIa) && !enDirecto && !await hayInternet()) {
      // Se ha ido internet: durante 2 minutos no se espera a la IA (respuesta al momento).
      _sinIaHasta = DateTime.now().add(const Duration(minutes: 2));
      Voz.i.sinInternet = true;
      return prefijo + t('talk.sinInternet');
    }
    if (data == null && !enDirecto && reloj.elapsed >= limite - const Duration(seconds: 5)) {
      return t('talk.lento');
    }
    if (data != null && esAdmin) {
      // Lo que la IA ha cambiado en la casa: se puede guardar para que la próxima vez sea instantáneo.
      unawaited(_detectarAprendible(texto, antes, (data['response']?['speech']?['plain']?['speech'] as String?) ?? ''));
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
    'por favor', 'porfa', 'porfavor', 'oye', 'hey', 'auré', 'aure', 'venga', 'vale',
    'me puedes', 'me podrías', 'me podrias', 'puedes', 'podrías', 'podrias', 'quieres',
    'quiero que', 'necesito que', 'haz el favor de', 'serías tan amable de', 'me haces el favor de',
    'ahora mismo', 'un momento',
  ];
  for (final x in fuera) {
    f = f.replaceAll(' $x ', ' ');
  }
  const verbos = {
    'encender': 'enciende', 'enciendas': 'enciende', 'apagar': 'apaga', 'apagues': 'apaga',
    'subir': 'sube', 'subas': 'sube', 'bajar': 'baja', 'bajes': 'baja', 'poner': 'pon', 'pongas': 'pon',
    'cambiar': 'cambia', 'cambies': 'cambia', 'abrir': 'abre', 'abras': 'abre', 'cerrar': 'cierra',
    'cierres': 'cierra', 'quitar': 'quita', 'quites': 'quita', 'activar': 'activa', 'actives': 'activa',
    'desactivar': 'desactiva', 'desactives': 'desactiva', 'decir': 'di', 'digas': 'di', 'parar': 'para',
    'pares': 'para', 'añadir': 'añade', 'añadas': 'añade', 'ponerme': 'pon', 'recordar': 'recuerda',
  };
  verbos.forEach((de, a) => f = f.replaceAll(' $de ', ' $a '));
  // "enciéndeme la luz" -> "enciende la luz"
  f = f.replaceAllMapped(RegExp(r' (enciéndeme|apágame|súbeme|bájame|ponme|cámbiame|ábreme|ciérrame) '), (m) {
    const mapa = {
      'enciéndeme': 'enciende', 'apágame': 'apaga', 'súbeme': 'sube', 'bájame': 'baja', 'ponme': 'pon',
      'cámbiame': 'cambia', 'ábreme': 'abre', 'ciérrame': 'cierra',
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

/// Casa de muestra: responde como una de verdad, pero todo ocurre dentro del móvil.
/// Sirve para enseñar Auré sin conexión y para ver una casa antes de instalarla.
class CasaDeMuestra extends HaHome {
  CasaDeMuestra(this.muestra, this.estancias, {this.extras = const [], this.inicio = const {}, this.focos = const {}})
      : super(const ['http://muestra.aure.invalid'], 'muestra');

  final String muestra;

  /// (id de la estancia, nombre, [(entidad, nombre)])
  final List<(String, String, List<(String, String)>)> estancias;

  /// Aparatos que no salen en las imágenes: {area, id, nombre, estado, datos}.
  final List<Map<String, dynamic>> extras;

  /// Cómo empieza cada luz: {nivel: 0-100, k: kelvin o hs: [tono, saturación]}. Las que no están, apagadas.
  final Map<String, Map<String, dynamic>> inicio;

  /// Luces que en realidad son un grupo de focos.
  final Map<String, int> focos;
  Timer? _temporizador;

  void _poner(String id, String nombre, String estado, String? area, [Map<String, dynamic> datos = const {}]) {
    entities[id] = HaEntity(id, estado, {'friendly_name': nombre, ...datos});
    if (area != null) _areaDirecta[id] = area;
  }

  static const _luz = {
    'supported_color_modes': ['hs', 'color_temp'],
    'min_color_temp_kelvin': 2200,
    'max_color_temp_kelvin': 6500,
  };

  @override
  Future<void> start() async {
    nombreCasa = estancias.length > 5 ? 'Villa' : t('viva.verMiCasa');
    esAdmin = true;
    primeroLocal = true;
    areas = [for (final (id, nombre, _) in estancias) HaArea(id, nombre)];
    var n = 0;
    for (final (area, _, aparatos) in estancias) {
      for (final (id, nombre) in aparatos) {
        final dominio = id.split('.').first;
        if (dominio == 'light' && extras.isNotEmpty) {
          _luzDeVilla(id, nombre, area);
        } else if (dominio == 'light') {
          final si = estancias.length < 5 || n % 5 != 3;
          final azul = id == 'light.luz_dormitorio';
          _poner(id, nombre, si ? 'on' : 'off', area, {
            ..._luz,
            if (si) 'brightness': azul ? 200 : 165,
            if (azul) ...{'color_mode': 'hs', 'hs_color': [220.0, 92.0], 'rgb_color': [20, 93, 255]} else ...{'color_mode': 'color_temp', 'color_temp_kelvin': 2700},
          });
          n++;
        } else if (dominio == 'remote') {
          _poner(id, nombre, inicio.containsKey(id) ? 'on' : 'off', area, {'current_activity': 'com.google.android.apps.tv.launcherx'});
        } else if (dominio == 'media_player') {
          _poner(id, nombre, 'off', area, {'supported_features': 152463, 'volume_level': .3});
        } else {
          _poner(id, nombre, inicio.containsKey(id) ? 'on' : 'off', area);
        }
      }
    }
    for (final x in extras) {
      _poner(x['id'] as String, t(x['nombre'] as String), x['estado'] as String? ?? 'off', x['area'] as String?, Map<String, dynamic>.from(x['datos'] as Map? ?? const {}));
    }
    final primera = estancias.first.$1;
    if (extras.isEmpty) _poner('climate.muestra', t('viva.climaMuestra'), 'heat', primera, {
      'current_temperature': 21.4,
      'temperature': 21.5,
      'min_temp': 16,
      'max_temp': 28,
      'hvac_modes': ['off', 'heat', 'cool'],
      'hvac_action': 'idle',
    });
    if (extras.isEmpty) _poner('cover.muestra', t('viva.persianaMuestra'), 'open', primera, {'current_position': 100, 'supported_features': 15});
    _poner('weather.muestra', 'Casa', 'sunny', null, {'temperature': 17.0});
    _poner('script.aure_aire_caliente', 'Aire caliente', 'off', null);
    status = HaStatus.connected;
    _avisar();
  }

  static List<int> _deHs(List<dynamic> hs) {
    final h = (hs[0] as num).toDouble() / 60, s = (hs[1] as num).toDouble() / 100;
    double f(double n) {
      final q = (n + h) % 6;
      final m = [q, 4 - q, 1.0].reduce((a, b) => a < b ? a : b);
      return 1 - s * (m < 0 ? 0 : m);
    }

    return [for (final n in [5.0, 3.0, 1.0]) (f(n) * 255).round()];
  }

  void _luzDeVilla(String id, String nombre, String area) {
    final x = inicio[id];
    final nivel = (x?['nivel'] as num?)?.toDouble() ?? 0;
    final hs = x?['hs'] as List?;
    final datos = <String, dynamic>{
      ..._luz,
      if (nivel > 0) 'brightness': (nivel * 2.55).round(),
      if (hs != null) ...{'color_mode': 'hs', 'hs_color': hs, 'rgb_color': _deHs(hs)} else ...{'color_mode': 'color_temp', 'color_temp_kelvin': (x?['k'] as num?)?.toInt() ?? 2900},
    };
    final n = focos[id] ?? 0;
    final hijos = [for (var i = 1; i <= n; i++) '${id}_$i'];
    _poner(id, nombre, nivel > 0 ? 'on' : 'off', area, {...datos, if (n > 1) 'entity_id': hijos});
    // Los focos no tienen habitación propia: se ven al abrir su grupo.
    if (n > 1) {
      for (final (i, h) in hijos.indexed) {
        _poner(h, '$nombre ${i + 1}', nivel > 0 ? 'on' : 'off', null, datos);
      }
    }
  }

  /// Un grupo manda en sus focos, y sus focos dicen cómo está el grupo.
  void _acompasar(String id) {
    final e = entities[id];
    if (e == null) return;
    final hijos = e.attributes['entity_id'];
    if (hijos is List) {
      for (final h in hijos) {
        final f = entities[h];
        if (f != null) entities[f.id] = HaEntity(f.id, e.state, {...e.attributes, 'friendly_name': f.name}..remove('entity_id'));
      }
      return;
    }
    final padre = id.replaceFirst(RegExp(r'_\d+$'), '');
    final p = padre == id ? null : entities[padre];
    if (p?.attributes['entity_id'] is! List) return;
    final on = [for (final h in p!.attributes['entity_id'] as List) if (entities[h]?.isOn ?? false) entities[h]!];
    if (on.isEmpty) {
      _cambiar(padre, 'off');
    } else {
      final media = on.map((x) => x.brightness).reduce((a, b) => a + b) / on.length;
      _cambiar(padre, 'on', {'brightness': (media * 255).round()});
    }
  }

  /// Las cámaras de la villa enseñan su vista de día o de noche.
  @override
  Future<Uint8List?> fotoCamara(String id) async {
    final h = DateTime.now().hour;
    final nombre = '${id.split('_').last}-${h >= 8 && h < 18 ? 'dia' : 'noche'}';
    try {
      return (await rootBundle.load('assets/casa/camaras/$nombre.jpg')).buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> renovarSiNecesario() async => true;

  @override
  Future<List<Evento>> eventosHoy() async => const [];

  bool _esFoco(HaEntity e) {
    final padre = e.id.replaceFirst(RegExp(r'_\d+$'), '');
    return padre != e.id && entities[padre]?.attributes['entity_id'] is List;
  }

  @override
  List<HaEntity> get devices => super.devices.where((e) => !_esFoco(e)).toList();

  @override
  int get lightsOn => entities.values.where((e) => e.domain == 'light' && e.isOn && !_esFoco(e)).length;

  List<String> get _teles => entities.keys.where((k) => k.startsWith('remote.')).toList();

  void _cambiar(String id, String estado, [Map<String, dynamic> datos = const {}]) {
    final e = entities[id];
    if (e != null) entities[id] = HaEntity(id, estado, {...e.attributes, ...datos});
  }

  @override
  Future<bool> service(String domain, String service, Map<String, dynamic> data, {Map<String, HaEntity>? estadoAnterior}) async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final ids = service == 'turn_on' && domain == 'script' ? [data['entity_id'] as String] : _idsObjetivo(data['entity_id']);
    for (final id in ids) {
      final e = entities[id];
      if (e == null) continue;
      switch (e.domain) {
        case 'script':
          _temporizador?.cancel();
          for (final x in entities.keys.where((k) => k.startsWith('switch.') && extras.isEmpty).toList()) {
            if (service == 'turn_on') {
              _cambiar(x, 'on');
              final min = ((data['variables'] as Map?)?['minutos'] as num?)?.toInt() ?? 20;
              _temporizador = Timer(Duration(minutes: min), () {
                _cambiar(x, 'off');
                _avisar();
              });
            }
          }
        case 'light':
          if (service == 'turn_off' || (service == 'toggle' && e.isOn)) {
            _cambiar(id, 'off');
          } else {
            final pct = data['brightness_pct'] as num?;
            final hs = data['hs_color'], k = data['color_temp_kelvin'] as num?;
            List<int>? rgb;
            if (hs is List) {
              rgb = _deHs(hs);
            }
            final antes = Map<String, dynamic>.of(e.attributes);
            if (k != null) antes.removeWhere((c, _) => c == 'hs_color' || c == 'rgb_color');
            entities[id] = HaEntity(id, 'on', {
              ...antes,
              'brightness': pct == null ? (e.attributes['brightness'] ?? 190) : (pct * 2.55).round(),
              if (rgb != null) ...{'color_mode': 'hs', 'hs_color': hs, 'rgb_color': rgb},
              if (k != null) ...{'color_mode': 'color_temp', 'color_temp_kelvin': k},
            });
          }
          _acompasar(id);
        case 'lock':
          _cambiar(id, service == 'lock' ? 'locked' : 'unlocked');
        case 'alarm_control_panel':
          _cambiar(id, service == 'alarm_disarm' ? 'disarmed' : 'armed_home');
        case 'remote':
          if (service == 'send_command') break;
          final app = data['activity'] as String?;
          final si = service == 'turn_on' || (service == 'toggle' && !e.isOn);
          _cambiar(id, si ? 'on' : 'off', {'current_activity': app ?? (si && !e.isOn ? 'com.google.android.apps.tv.launcherx' : e.attributes['current_activity'])});
        case 'media_player':
          _cambiar(id, switch (service) { 'turn_off' => 'off', 'media_pause' => 'paused', 'media_play' || 'media_play_pause' => 'playing', 'turn_on' => 'idle', _ => e.state },
              {if (data['volume_level'] != null) 'volume_level': data['volume_level']});
        case 'cover':
          final p = data['position'] as num?;
          final abierta = p != null ? p > 0 : service.startsWith('open');
          _cambiar(id, abierta ? 'open' : 'closed', {'current_position': p ?? (abierta ? 100 : 0)});
        case 'climate':
          _cambiar(id, (data['hvac_mode'] as String?) ?? e.state, {if (data['temperature'] != null) 'temperature': data['temperature']});
        default:
          _cambiar(id, service == 'turn_on' ? 'on' : service == 'turn_off' ? 'off' : (e.isOn ? 'off' : 'on'));
      }
    }
    _avisar();
    return true;
  }

  @override
  Future<bool> ya(String domain, String service, Map<String, dynamic> data) => this.service(domain, service, data);

  @override
  Future<bool> guardarScript(String id, Map<String, dynamic> config) async => true;

  /// Entiende lo básico, para poder hablarle también en la casa de muestra.
  @override
  Future<String> talk(String texto, {void Function()? alPensar, void Function(String frase)? alFrase}) async {
    await Future<void>.delayed(const Duration(milliseconds: 450));
    var f = texto.toLowerCase();
    const tildes = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ñ': 'n'};
    tildes.forEach((a, b) => f = f.replaceAll(a, b));
    String llano(String s) {
      var r = s.toLowerCase();
      tildes.forEach((a, b) => r = r.replaceAll(a, b));
      return r;
    }

    bool hay(String patron) => RegExp(patron).hasMatch(f);
    final apagar = hay(r'apag|quita|cierra|turn off|switch off|baja del todo');
    if (hay(r'tod[oa]|everything|all the') && apagar) {
      await service('light', 'turn_off', {'entity_id': idsOf('light')});
      await service('switch', 'turn_off', {'entity_id': idsOf('switch')});
      await service('remote', 'turn_off', {'entity_id': _teles});
      ultimaFueAccion = true;
      return t('viva.r.todo');
    }
    String? area;
    for (final (id, nombre, _) in estancias) {
      if (f.contains(llano(nombre)) || f.contains(id)) area = id;
    }
    if (hay(r'aire|calefact|calor|heater') && !hay(r'luz|light')) {
      final sw = extras.isEmpty ? idsOf('switch').firstOrNull : null;
      if (sw != null) {
        final min = int.tryParse(RegExp(r'(\d+)\s*min').firstMatch(f)?.group(1) ?? '') ?? 20;
        apagar ? await service('switch', 'turn_off', {'entity_id': sw}) : await service('script', 'turn_on', {'entity_id': 'script.aure_aire_caliente', 'variables': {'minutos': min}});
        ultimaFueAccion = true;
        return apagar ? t('viva.r.aireNo') : t('viva.r.aire', {'n': '$min'});
      }
    }
    for (final (clave, app) in const [
      ('netflix', 'https://www.netflix.com'),
      ('youtube', 'https://www.youtube.com'),
      ('spotify', 'spotify://'),
      ('disney', 'https://www.disneyplus.com'),
      ('prime', 'https://app.primevideo.com'),
    ]) {
      if (f.contains(clave) && !apagar && _teles.isNotEmpty) {
        await service('remote', 'turn_on', {'entity_id': _teles, 'activity': app});
        ultimaFueAccion = true;
        return t('viva.r.tele');
      }
    }
    if (hay(r'\btele\b|television|\btv\b') && !hay(r'luz|light|color|azul|roj|verde|calid|blanc|%')) {
      await service('remote', apagar ? 'turn_off' : 'turn_on', {'entity_id': _teles});
      ultimaFueAccion = true;
      return apagar ? t('viva.r.teleNo') : t('viva.r.tele');
    }
    if (area == null && hay(r'\btele\b')) area = estancias.first.$1;
    final luces = [for (final e in area == null ? lights : inArea(area)) if (e.domain == 'light') e.id];
    if (luces.isEmpty) return t('viva.r.prueba');
    if (apagar) {
      await service('light', 'turn_off', {'entity_id': luces});
      ultimaFueAccion = true;
      return t('viva.r.luzNo', {'h': areaName(area) ?? t('viva.r.casa')});
    }
    final datos = <String, dynamic>{};
    for (final (p, h, s) in const [(r'azul|blue', 220.0, 92.0), (r'roj|red', 4.0, 95.0), (r'verde|green', 140.0, 80.0), (r'violeta|morad|lila|purple', 264.0, 85.0), (r'naranja|orange', 24.0, 92.0), (r'rosa|pink', 330.0, 70.0)]) {
      if (hay(p)) datos['hs_color'] = [h, s];
    }
    if (hay(r'calid|warm')) datos['color_temp_kelvin'] = 2700;
    if (hay(r'blanc|fria|white|cool')) datos['color_temp_kelvin'] = 5500;
    final pct = int.tryParse(RegExp(r'(\d+)\s*(%|por ciento|percent)').firstMatch(f)?.group(1) ?? '');
    if (pct != null) datos['brightness_pct'] = pct.clamp(1, 100);
    if (pct == null && hay(r'baja|dim')) datos['brightness_pct'] = 25;
    if (pct == null && hay(r'sube|brighter')) datos['brightness_pct'] = 90;
    if (datos.isEmpty && !hay(r'encien|pon|luz|light|on\b')) return t('viva.r.prueba');
    await service('light', 'turn_on', {'entity_id': luces, ...datos});
    ultimaFueAccion = true;
    return t('viva.r.luz', {'h': areaName(area) ?? t('viva.r.casa')});
  }

  @override
  void dispose() {
    _temporizador?.cancel();
    super.dispose();
  }
}
