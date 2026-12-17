import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import 'alertas.dart';
import 'conecta/catalogo_cache.dart';
import 'conecta/solicitudes.dart';
import 'ha/ha_home.dart';
import 'i18n.dart';
import 'migraciones.dart';

/// Una petición de Auré (o de Haspeer) que necesita la aprobación del propietario.
class Permiso {
  Permiso({
    required this.id,
    required this.titulo,
    this.detalle = '',
    this.importe = '',
    this.seguro = false,
    this.clave = '',
    this.categoria = '',
    this.metodo = '',
    this.proveedor = '',
    this.origen = '',
    this.destino = '',
    this.hora = '',
    DateTime? expira,
  }) : expira = expira ?? DateTime.now().add(const Duration(minutes: 5));

  /// transporte, comida, supermercado, compras, otros…
  final String categoria;

  /// "Visa ··1234" (nunca la tarjeta completa).
  final String metodo;

  /// Cabify, Uber, Glovo…
  final String proveedor;
  final String origen;
  final String destino;

  /// Hora de recogida o de entrega.
  final String hora;

  final String id;
  final String titulo;
  final String detalle;
  final String importe;

  /// Pagos, puertas, accesos: piden huella, Face ID o el PIN del dispositivo.
  final bool seguro;

  /// Tipo de acción (por ejemplo "uber"), para poder "permitir siempre".
  final String clave;
  final DateTime expira;

  factory Permiso.desde(Map<String, dynamic> d) {
    bool siNo(dynamic v) => v == true || v.toString().toLowerCase() == 'true';
    return Permiso(
      id: d['id'].toString(),
      titulo: (d['titulo'] ?? '').toString(),
      detalle: (d['detalle'] ?? '').toString(),
      importe: (d['importe'] ?? '').toString(),
      seguro: siNo(d['seguro']),
      clave: (d['clave'] ?? '').toString(),
      categoria: (d['categoria'] ?? '').toString(),
      metodo: (d['metodo'] ?? '').toString(),
      proveedor: (d['proveedor'] ?? '').toString(),
      origen: (d['origen'] ?? '').toString(),
      destino: (d['destino'] ?? '').toString(),
      hora: (d['hora'] ?? '').toString(),
      expira: DateTime.tryParse((d['expira'] ?? '').toString())?.toLocal(),
    );
  }
}

/// Lo que se decidió (para el registro).
class Decision {
  Decision(this.titulo, this.aprobado, this.cuando, {this.automatico = false});

  final String titulo;
  final bool aprobado;
  final DateTime cuando;
  final bool automatico;

  Map<String, dynamic> toJson() => {
        't': titulo,
        'a': aprobado,
        'c': cuando.toIso8601String(),
        'auto': automatico
      };

  factory Decision.fromJson(Map<String, dynamic> j) => Decision(
        (j['t'] ?? '').toString(),
        j['a'] == true,
        DateTime.tryParse((j['c'] ?? '').toString()) ?? DateTime.now(),
        automatico: j['auto'] == true,
      );
}

/// Gestiona las peticiones de permiso: las recibe, las muestra y envía la respuesta.
class PermisosStore extends ChangeNotifier {
  PermisosStore({CatalogoConectaStore? catalogoStore})
      : _catalogoStore = catalogoStore ?? CatalogoConectaStore();

  static final PermisosStore i = PermisosStore();
  static const _almacen = FlutterSecureStorage();

  HaHome? _home;
  final List<Permiso> pendientes = [];

  /// Aviso breve para todas las pantallas: "Confirmado por Dani", "Aprobado dentro del límite"…
  final aviso = ValueNotifier<String?>(null);
  Timer? _quitarAviso;

  /// Pedidos en marcha (los cuenta Haspeer con el evento aure_pedido).
  final Map<String, Pedido> pedidos = {};

  /// Servicios que Haspeer pide conectar a esta persona (Cabify, Glovo…).
  final List<Conexion> conexiones = [];

  /// Estado de los servicios de esta persona (lo manda Haspeer con aure_servicios).
  Map<String, String>? servicios;

  /// Catálogo remoto validado. Si [origen] es `guardado`, el servidor todavía
  /// no ha contestado en esta conexión y se conserva el último catálogo bueno.
  CatalogoConectaValidado? catalogoConecta;
  final CatalogoConectaStore _catalogoStore;
  String? _contextoCatalogo;
  final Map<String, _ConexionPendiente> _conexionesPendientes = {};

  /// Pide a Haspeer la lista de servicios conectados de esta persona.
  void pedirServicios() {
    final quien = _home?.usuarioNombre;
    if (quien == null) return;
    unawaited(_cargarCatalogoGuardado());
    _home?.lanzarEvento('aure_pedir_servicios', {'persona': quien});
  }

  /// Pide una URL OAuth y espera la respuesta de esta persona y servicio.
  Future<Conexion> pedirConexion(
    String servicio, {
    Duration espera = const Duration(seconds: 12),
  }) {
    final quien = _home?.usuarioNombre;
    if (quien == null || servicio.trim().isEmpty) {
      return Future<Conexion>.error(const ConexionNoDisponible());
    }
    final clave = _claveServicio(servicio);
    final existente = _conexionesPendientes[clave];
    if (existente != null) return existente.completer.future;
    final completer = Completer<Conexion>();
    final timer = Timer(espera, () {
      final pendiente = _conexionesPendientes.remove(clave);
      if (pendiente != null && !pendiente.completer.isCompleted) {
        pendiente.completer.completeError(ConexionTiempoAgotado(servicio));
      }
    });
    _conexionesPendientes[clave] = _ConexionPendiente(completer, timer);
    _home?.lanzarEvento(
        'aure_pedir_conexion', {'persona': quien, 'servicio': servicio});
    return completer.future;
  }

  void desconectarServicio(String servicio) {
    final quien = _home?.usuarioNombre;
    if (quien == null) return;
    _home?.lanzarEvento(
        'aure_desconectar_servicio', {'persona': quien, 'servicio': servicio});
  }

  void descartarConexion(Conexion c) {
    conexiones.removeWhere((x) => x.id == c.id);
    notifyListeners();
  }

  void _avisoBreve(String texto) {
    aviso.value = texto;
    _quitarAviso?.cancel();
    _quitarAviso = Timer(const Duration(seconds: 5), () => aviso.value = null);
  }

  List<Decision> historial = [];
  Set<String> siempre = {};
  Timer? _limpieza;
  DateTime? _ultimaSincronizacionConecta;

  Future<void> conectar(HaHome home) async {
    _home = home;
    home.escucharEventos(_alEvento);
    home.addListener(_alCambiarCasa);
    await _cargar();
    _limpieza =
        Timer.periodic(const Duration(seconds: 15), (_) => _quitarCaducados());
    // El propietario instala en Home Assistant los scripts que piden el permiso.
    unawaited(_instalarCuandoSeaAdmin(home));
    _alCambiarCasa();
  }

  void desconectar() {
    _home?.dejarDeEscucharEventos(_alEvento);
    _home?.removeListener(_alCambiarCasa);
    _home = null;
    _limpieza?.cancel();
    _ultimaSincronizacionConecta = null;
    pendientes.clear();
    conexiones.clear();
    servicios = null;
    catalogoConecta = null;
    _contextoCatalogo = null;
    _cancelarConexionesPendientes(const ConexionNoDisponible());
    pedidos.clear();
    notifyListeners();
  }

  void _alCambiarCasa() {
    final home = _home;
    if (home == null) return;
    unawaited(_cargarCatalogoGuardado());
    if (!home.esAdmin || home.status != HaStatus.connected) return;
    final ahora = DateTime.now();
    final ultima = _ultimaSincronizacionConecta;
    if (ultima != null &&
        ahora.difference(ultima) < const Duration(seconds: 30)) return;
    _ultimaSincronizacionConecta = ahora;
    unawaited(SolicitudesConectaStore().sincronizar(home));
  }

  Future<void> _cargarCatalogoGuardado() async {
    final home = _home;
    final persona = home?.usuarioNombre;
    if (home == null ||
        persona == null ||
        persona.trim().isEmpty ||
        home.baseUrl.trim().isEmpty) return;
    final contexto =
        CatalogoConectaStore.clavePara(casa: home.baseUrl, persona: persona);
    if (_contextoCatalogo == contexto) return;
    _contextoCatalogo = contexto;
    final guardado =
        await _catalogoStore.leer(casa: home.baseUrl, persona: persona);
    if (_home != home || _contextoCatalogo != contexto) return;
    if (catalogoConecta?.origen == OrigenCatalogoConecta.servidor) return;
    if (guardado != null) {
      catalogoConecta = guardado;
      servicios = guardado.estados;
      notifyListeners();
    }
  }

  Future<void> _instalarCuandoSeaAdmin(HaHome home) async {
    // Esperamos a saber quién está conectado.
    for (var i = 0; i < 20 && home.usuarioNombre == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (!home.esAdmin) return;
    // Ayudantes donde viven los límites y el gasto del mes (se editan desde Servicios).
    for (final (nombre, id) in const [
      ('Auré límites', 'aure_limites'),
      ('Auré gasto mes', 'aure_gasto_mes')
    ]) {
      if (!home.entities.containsKey('input_text.$id')) {
        try {
          await home.pedirWs({
            'type': 'input_text/create',
            'name': nombre,
            'max': 255,
            'min': 0,
            'icon': 'mdi:cash-lock'
          });
        } catch (_) {}
      }
    }
    // El script se reinstala si es de una versión anterior.
    final actual = await home.leerScript('aure_pedir_permiso');
    if (actual == null ||
        !(actual['description']?.toString() ?? '').contains(_versionScript)) {
      await home.guardarScript('aure_pedir_permiso', scriptPedirPermiso());
    }
    if (!await home.existeAutomatizacion('aure_pedidos_en_casa')) {
      await home.guardarAutomatizacion(
          'aure_pedidos_en_casa', _automatizacionPedidos);
    }
    // Arreglos en las automatizaciones de la casa que trae esta versión.
    await migrarCasa(home);
  }

  // ---------- Límites y gasto ----------

  /// Límites guardados en Home Assistant (los aplica el script aunque la app esté cerrada).
  Limites get limites {
    final s = _home?.entities['input_text.aure_limites']?.state ?? '';
    try {
      if (s.startsWith('{'))
        return Limites.desde(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {}
    return Limites();
  }

  Future<void> guardarLimites(Limites l) async {
    await _home?.service('input_text', 'set_value', {
      'entity_id': 'input_text.aure_limites',
      'value': jsonEncode(l.toJson()),
    });
  }

  /// Lo gastado este mes con permiso de Auré.
  double get gastoMes {
    final s = _home?.entities['input_text.aure_gasto_mes']?.state ?? '';
    try {
      if (!s.startsWith('{')) return 0;
      final j = jsonDecode(s) as Map<String, dynamic>;
      final mes = DateTime.now().toIso8601String().substring(0, 7);
      return j['mes'] == mes ? (j['total'] as num?)?.toDouble() ?? 0 : 0;
    } catch (_) {
      return 0;
    }
  }

  /// Historial de gastos de los últimos 60 días (lo apunta el script en el registro de la casa).
  Future<List<Gasto>> historialGastos() async {
    final home = _home;
    if (home == null) return [];
    try {
      final r = await home.pedirWs({
        'type': 'logbook/get_events',
        'start_time': DateTime.now()
            .subtract(const Duration(days: 60))
            .toUtc()
            .toIso8601String(),
        'entity_ids': ['script.aure_pedir_permiso'],
      });
      final lista = r is List ? r : const [];
      final gastos = <Gasto>[];
      for (final e in lista) {
        if (e is! Map) continue;
        final g =
            Gasto.desdeRegistro(e['message']?.toString() ?? '', e['when']);
        if (g != null) gastos.add(g);
      }
      gastos.sort((a, b) => b.cuando.compareTo(a.cuando));
      return gastos;
    } catch (_) {
      return [];
    }
  }

  void _alEvento(String tipo, Map<String, dynamic> datos) {
    final home = _home;
    if (home == null) return;
    // Conexión de servicios: va a la persona concreta (aunque no sea la propietaria).
    final destinatario =
        (datos['persona'] ?? '').toString().trim().toLowerCase();
    final usuario = (home.usuarioNombre ?? '').trim().toLowerCase();
    final paraMi = destinatario.isNotEmpty &&
        usuario.isNotEmpty &&
        destinatario == usuario;
    if (tipo == 'aure_conectar_servicio') {
      if (!paraMi) return;
      final c = Conexion.desde(datos);
      final pendiente =
          _conexionesPendientes.remove(_claveServicio(c.servicio));
      pendiente?.timer.cancel();
      if (c.uriSegura == null || c.expira.isBefore(DateTime.now())) {
        if (pendiente != null && !pendiente.completer.isCompleted) {
          pendiente.completer.completeError(ConexionUrlInvalida(c.servicio));
        }
        return;
      }
      conexiones.removeWhere((x) => x.id == c.id || x.servicio == c.servicio);
      conexiones.add(c);
      if (pendiente != null && !pendiente.completer.isCompleted) {
        pendiente.completer.complete(c);
      }
      notifyListeners();
      Alertas.notificar(t('serv.conectarNotif', {'s': c.servicio}), c.motivo);
      return;
    }
    if (tipo == 'aure_servicio_conectado') {
      if (!paraMi) return;
      final servicio = (datos['servicio'] ?? '').toString();
      conexiones.removeWhere(
          (x) => x.id == datos['id']?.toString() || x.servicio == servicio);
      final ok = datos['ok'] == true || datos['ok'].toString() == 'true';
      _avisoBreve(
          t(ok ? 'serv.conectadoOk' : 'serv.conectadoMal', {'s': servicio}));
      pedirServicios();
      notifyListeners();
      return;
    }
    if (tipo == 'aure_servicios') {
      if (!paraMi) return;
      // El sobre del evento solo admite el destinatario y el documento de
      // catálogo. También se rechazan campos desconocidos fuera del documento:
      // no se evalúa ni se abre ninguna URL recibida aquí.
      final anidado = datos.containsKey('catalogo');
      final camposPermitidos = anidado
          ? const {'persona', 'catalogo'}
          : const {'persona', 'version', 'servicios'};
      if (datos.keys.any((campo) => !camposPermitidos.contains(campo))) return;
      final documento = anidado
          ? datos['catalogo']
          : {
              'version': datos['version'],
              'servicios': datos['servicios'],
            };
      final validado = ValidadorCatalogoConecta.validar(documento);
      if (validado == null) return;
      final actual = catalogoConecta;
      if (actual != null &&
          actual.origen == OrigenCatalogoConecta.servidor &&
          validado.version < actual.version) return;
      catalogoConecta = validado;
      servicios = validado.estados;
      notifyListeners();
      final persona = home.usuarioNombre;
      if (persona != null) {
        unawaited(_catalogoStore
            .guardar(
              casa: home.baseUrl,
              persona: persona,
              catalogo: validado,
            )
            .catchError((_) {}));
      }
      return;
    }
    if (!home.esAdmin) return;
    if (tipo == 'aure_permiso_solicitado') {
      final p = Permiso.desde(datos);
      if (p.expira.isBefore(DateTime.now()) ||
          pendientes.any((x) => x.id == p.id)) return;
      // "Permitir siempre" (nunca para acciones seguras).
      if (!p.seguro && p.clave.isNotEmpty && siempre.contains(p.clave)) {
        _enviar(p, true, automatico: true);
        return;
      }
      pendientes.add(p);
      notifyListeners();
      Alertas.notificar(t('perm.notif'), p.titulo);
    } else if (tipo == 'aure_permiso_respuesta') {
      // Respondida en otro dispositivo: quitamos la tarjeta aquí también y decimos quién fue.
      final antes = pendientes.length;
      final cual =
          pendientes.where((x) => x.id == datos['id'].toString()).firstOrNull;
      pendientes.removeWhere((x) => x.id == datos['id'].toString());
      if (pendientes.length != antes) {
        notifyListeners();
        final quien = (datos['quien'] ?? '').toString();
        final aprobado =
            datos['aprobado'] == true || datos['aprobado'].toString() == 'true';
        if (cual != null && quien.isNotEmpty && quien != home.usuarioNombre) {
          _avisoBreve(t(aprobado ? 'serv.confirmadoPor' : 'serv.canceladoPor',
              {'q': quien}));
        }
      }
    } else if (tipo == 'aure_permiso_auto') {
      _avisoBreve(t('serv.autoAprobado', {
        't': (datos['titulo'] ?? '').toString(),
        'i': (datos['importe'] ?? '').toString()
      }));
    } else if (tipo == 'aure_pedido') {
      final p = Pedido.desde(datos);
      if (p.id.isEmpty) return;
      if (p.terminado) {
        pedidos.remove(p.id);
      } else {
        pedidos[p.id] = p;
      }
      notifyListeners();
    }
  }

  static String _claveServicio(String servicio) =>
      servicio.trim().toLowerCase();

  void _cancelarConexionesPendientes(Object error) {
    final pendientes = _conexionesPendientes.values.toList(growable: false);
    _conexionesPendientes.clear();
    for (final pendiente in pendientes) {
      pendiente.timer.cancel();
      if (!pendiente.completer.isCompleted)
        pendiente.completer.completeError(error);
    }
  }

  void _quitarCaducados() {
    final antes = pendientes.length;
    pendientes.removeWhere((p) => p.expira.isBefore(DateTime.now()));
    final c0 = conexiones.length;
    conexiones.removeWhere((c) => c.expira.isBefore(DateTime.now()));
    if (conexiones.length != c0) notifyListeners();
    if (pendientes.length != antes) notifyListeners();
  }

  /// Responde a una petición. Si es segura y se aprueba, pide huella / Face ID / PIN.
  /// [modificar]: no se aprueba todavía; Auré pregunta qué cambiar.
  Future<bool> responder(Permiso p, bool aprobado,
      {bool recordar = false, bool modificar = false}) async {
    if (aprobado && p.seguro && !await _verificarIdentidad(p.titulo))
      return false;
    if (modificar) {
      _enviar(p, false, modificar: true);
      return true;
    }
    if (aprobado && recordar && !p.seguro && p.clave.isNotEmpty) {
      siempre.add(p.clave);
      await _almacen.write(
          key: 'permisos_siempre', value: jsonEncode(siempre.toList()));
    }
    _enviar(p, aprobado);
    return true;
  }

  void _enviar(Permiso p, bool aprobado,
      {bool automatico = false, bool modificar = false}) {
    _home?.lanzarEvento('aure_permiso_respuesta', {
      'id': p.id,
      'aprobado': aprobado,
      'modificar': modificar,
      'quien': _home?.usuarioNombre ?? '',
    });
    pendientes.removeWhere((x) => x.id == p.id);
    historial.insert(0,
        Decision(p.titulo, aprobado, DateTime.now(), automatico: automatico));
    if (historial.length > 50) historial = historial.sublist(0, 50);
    notifyListeners();
    unawaited(_almacen.write(
        key: 'permisos_historial',
        value: jsonEncode(historial.map((d) => d.toJson()).toList())));
  }

  Future<void> olvidarPermitidos() async {
    siempre.clear();
    notifyListeners();
    await _almacen.delete(key: 'permisos_siempre');
  }

  Future<bool> _verificarIdentidad(String motivo) async {
    try {
      final auth = LocalAuthentication();
      // Una acción sensible nunca se aprueba si el dispositivo no puede
      // verificar a su propietario. Antes se aceptaba justo en este caso.
      if (!await auth.isDeviceSupported()) return false;
      return await auth.authenticate(localizedReason: motivo);
    } catch (_) {
      return false;
    }
  }

  Future<void> _cargar() async {
    try {
      final h = await _almacen.read(key: 'permisos_historial');
      if (h != null) {
        historial = (jsonDecode(h) as List)
            .map((e) => Decision.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
      final s = await _almacen.read(key: 'permisos_siempre');
      if (s != null)
        siempre = (jsonDecode(s) as List).map((e) => e.toString()).toSet();
    } catch (_) {}
  }
}

/// Haspeer pide a esta persona que conecte un servicio (inicia sesión en la web oficial).
class Conexion {
  Conexion(
      {required this.id,
      required this.servicio,
      required this.url,
      this.motivo = '',
      DateTime? expira})
      : expira = expira ?? DateTime.now().add(const Duration(minutes: 15));

  final String id;
  final String servicio;
  final String url;
  final String motivo;
  final DateTime expira;

  /// Solo se aceptan destinos HTTPS sin credenciales embebidas.
  Uri? get uriSegura {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) return null;
    if (servicio.trim().toLowerCase() == 'spotify' &&
        uri.host.toLowerCase() != 'accounts.spotify.com') return null;
    return uri;
  }

  String get dominio => uriSegura?.host ?? '';

  factory Conexion.desde(Map<String, dynamic> d) => Conexion(
        id: (d['id'] ?? '').toString(),
        servicio: (d['servicio'] ?? '').toString(),
        url: (d['url'] ?? '').toString(),
        motivo: (d['motivo'] ?? '').toString(),
        expira: DateTime.tryParse((d['expira'] ?? '').toString())?.toLocal(),
      );
}

class _ConexionPendiente {
  _ConexionPendiente(this.completer, this.timer);
  final Completer<Conexion> completer;
  final Timer timer;
}

sealed class ErrorConexion implements Exception {
  const ErrorConexion();
}

class ConexionTiempoAgotado extends ErrorConexion {
  const ConexionTiempoAgotado(this.servicio);
  final String servicio;
}

class ConexionUrlInvalida extends ErrorConexion {
  const ConexionUrlInvalida(this.servicio);
  final String servicio;
}

class ConexionNoDisponible extends ErrorConexion {
  const ConexionNoDisponible();
}

/// Un pedido en marcha (viaje, comida, compra) que va contando Haspeer.
class Pedido {
  Pedido({
    required this.id,
    this.proveedor = '',
    this.titulo = '',
    this.estado = '',
    this.conductor = '',
    this.matricula = '',
    this.llegada = '',
  });

  final String id;
  final String proveedor;
  final String titulo;

  /// buscando, confirmado, en_camino, cerca, llegado, entregado, finalizado, cancelado
  final String estado;
  final String conductor;
  final String matricula;

  /// "3 min", "21:40"…
  final String llegada;

  bool get terminado => const {
        'entregado',
        'finalizado',
        'cancelado',
        'completado'
      }.contains(estado);

  factory Pedido.desde(Map<String, dynamic> d) => Pedido(
        id: (d['id'] ?? '').toString(),
        proveedor: (d['proveedor'] ?? '').toString(),
        titulo: (d['titulo'] ?? '').toString(),
        estado: (d['estado'] ?? '').toString().toLowerCase(),
        conductor: (d['conductor'] ?? '').toString(),
        matricula: (d['matricula'] ?? '').toString(),
        llegada: (d['llegada'] ?? d['eta'] ?? '').toString(),
      );
}

/// Límites de gasto: por debajo, se aprueba solo; categorías prohibidas, nunca.
class Limites {
  Limites(
      {Map<String, double>? porCategoria,
      this.mes = 0,
      Set<String>? prohibidas})
      : porCategoria = porCategoria ??
            {'comida': 25, 'transporte': 40, 'supermercado': 0, 'compras': 0},
        prohibidas =
            prohibidas ?? {'alcohol', 'tabaco', 'apuestas', 'medicamentos'};

  final Map<String, double> porCategoria;

  /// Tope de gasto al mes (0 = sin tope).
  double mes;
  final Set<String> prohibidas;

  static const categorias = [
    'transporte',
    'comida',
    'supermercado',
    'compras',
    'otros'
  ];
  static const sensibles = [
    'alcohol',
    'tabaco',
    'apuestas',
    'medicamentos',
    'armas'
  ];

  factory Limites.desde(Map<String, dynamic> j) => Limites(
        porCategoria: ((j['limites'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), (v as num).toDouble())),
        mes: (j['mes'] as num?)?.toDouble() ?? 0,
        prohibidas: ((j['prohibidas'] as List?) ?? const [])
            .map((e) => e.toString())
            .toSet(),
      );

  Map<String, dynamic> toJson() => {
        'limites': porCategoria.map((k, v) => MapEntry(k, v.round())),
        'mes': mes.round(),
        'prohibidas': prohibidas.toList(),
      };
}

/// Una línea del historial de gastos.
class Gasto {
  Gasto(this.aprobado, this.euros, this.categoria, this.titulo, this.quien,
      this.cuando);

  final bool aprobado;
  final double euros;
  final String categoria;
  final String titulo;
  final String quien;
  final DateTime cuando;

  /// Lee "✓ 18.40 € · transporte · Cabify al aeropuerto · Dani".
  static Gasto? desdeRegistro(String m, dynamic cuando) {
    final r = RegExp(r'^([✓✗]) ([\d.]+) € · ([^·]+) · (.+?)(?: · ([^·]+))?$')
        .firstMatch(m.trim());
    if (r == null) return null;
    DateTime fecha;
    if (cuando is num) {
      fecha = DateTime.fromMillisecondsSinceEpoch((cuando * 1000).round());
    } else {
      fecha = DateTime.tryParse(cuando?.toString() ?? '')?.toLocal() ??
          DateTime.now();
    }
    return Gasto(
        r.group(1) == '✓',
        double.tryParse(r.group(2)!) ?? 0,
        r.group(3)!.trim(),
        r.group(4)!.trim(),
        (r.group(5) ?? '').trim(),
        fecha);
  }
}

const _versionScript = '[v2]';

/// Final común de cada camino del script: apuntar el gasto, dejarlo en el registro y responder.
List<Map<String, dynamic>> _finalScript(
        String aprobado, String quien, String motivo) =>
    [
      {
        'variables': {
          'resultado': {
            'aprobado': aprobado,
            'quien': quien,
            'motivo': motivo,
            'modificar':
                "{{ wait.trigger.event.data.modificar | default(false) if wait is defined and wait.trigger is not none else false }}",
          },
        },
      },
      {
        'if': [
          {
            'condition': 'template',
            'value_template':
                '{{ resultado.aprobado | bool and euros | float(0) > 0 }}'
          },
        ],
        'then': [
          {
            'action': 'input_text.set_value',
            'target': {'entity_id': 'input_text.aure_gasto_mes'},
            'data': {
              'value':
                  "{\"mes\": \"{{ now().strftime('%Y-%m') }}\", \"total\": {{ (gasto | float(0) + euros | float(0)) | round(2) }}}",
            },
            'continue_on_error': true,
          },
        ],
      },
      {
        'action': 'logbook.log',
        'data': {
          'name': 'Auré',
          'entity_id': 'script.aure_pedir_permiso',
          'message':
              "{{ '✓' if resultado.aprobado | bool else '✗' }} {{ '%.2f' | format(euros | float(0)) }} € · {{ cat }} · {{ titulo }}{{ ' · ' ~ resultado.quien if resultado.quien else '' }}",
        },
      },
      {'stop': 'Respuesta', 'response_variable': 'resultado'},
    ];

/// Script de Home Assistant que pide permiso en la app y espera la respuesta.
/// Haspeer (o cualquier automatización) lo llama así y recibe {"aprobado": true/false, "quien", "motivo", "modificar"}:
///   action: script.aure_pedir_permiso
///   data: { titulo: "Cabify al aeropuerto", detalle: "Llega en 6 min", importe: 31.90, categoria: transporte,
///           metodo: "Visa ··1234", proveedor: Cabify, origen: Casa, destino: "Aeropuerto de Valencia",
///           hora: "07:00", seguro: true, clave: cabify }
/// Si la categoría está prohibida, se rechaza; si el importe cabe en el límite de su categoría (y en el
/// tope del mes), se aprueba solo; si no, aparece la tarjeta en los móviles y tablets autorizados.
Map<String, dynamic> scriptPedirPermiso() => {
      'alias': 'Auré · Pedir permiso',
      'description': 'Pide permiso al propietario en la app de Auré antes de una compra o acción importante, '
          'aplica los límites de gasto y devuelve si se ha aprobado. Creado por la app Auré $_versionScript.',
      'mode': 'parallel',
      'fields': {
        'titulo': {'description': 'Qué se quiere hacer', 'required': true, 'example': 'Cabify al aeropuerto'},
        'detalle': {'description': 'Más información', 'example': 'Llega en 6 minutos'},
        'importe': {'description': 'Precio en euros (número)', 'example': 31.9},
        'categoria': {'description': 'transporte, comida, supermercado, compras u otros', 'example': 'transporte'},
        'metodo': {'description': 'Método de pago, solo los últimos números', 'example': 'Visa ··1234'},
        'proveedor': {'description': 'Cabify, Uber, Glovo…', 'example': 'Cabify'},
        'origen': {'description': 'Desde dónde (viajes)', 'example': 'Casa'},
        'destino': {'description': 'Hasta dónde (viajes) o dirección de entrega', 'example': 'Aeropuerto de Valencia'},
        'hora': {'description': 'Hora de recogida o entrega', 'example': 'Mañana 07:00'},
        'seguro': {'description': 'Pide huella, Face ID o PIN al aprobar', 'example': true},
        'clave': {'description': 'Tipo de acción', 'example': 'cabify'},
      },
      'sequence': [
        {
          'variables': {
            'solicitud': '{{ now().timestamp() | int }}-{{ range(1000, 9999) | random }}',
            'lim': "{% set s = states('input_text.aure_limites') %}{{ s | from_json if s.startswith('{') else {} }}",
            'cat': "{{ (categoria | default('otros') | string | lower) or 'otros' }}",
            'euros': "{% set s = (importe | default('') | string) | replace(',', '.') %}{% set m = s | regex_findall('[0-9]+(?:[.][0-9]+)?') %}{{ m[0] | float if m else 0 }}",
            'gasto': "{% set g = states('input_text.aure_gasto_mes') %}{% set j = g | from_json if g.startswith('{') else {} %}{{ j.total | float(0) if j.mes | default('') == now().strftime('%Y-%m') else 0 }}",
          },
        },
        {
          'variables': {
            'prohibido': "{% set p = lim.prohibidas | default([]) | reject('eq', '') | list %}{{ cat in p or (p | length > 0 and (titulo | lower) is search(p | join('|'))) }}",
            'tope': "{{ (lim.limites | default({})).get(cat, 0) | float(0) }}",
            'tope_mes': "{{ lim.mes | default(0) | float(0) }}",
          },
        },
        {
          'choose': [
            {
              'conditions': [
                {'condition': 'template', 'value_template': '{{ prohibido }}'},
              ],
              'sequence': [
                {
                  'event': 'aure_aviso',
                  'event_data': {
                    'texto':
                        "He bloqueado «{{ titulo }}»: no está permitido en esta casa."
                  },
                },
                ..._finalScript('{{ false }}', '', 'prohibido'),
              ],
            },
            {
              'conditions': [
                {
                  'condition': 'template',
                  'value_template':
                      '{{ euros | float(0) > 0 and euros | float(0) <= tope | float(0) and (tope_mes | float(0) == 0 or gasto | float(0) + euros | float(0) <= tope_mes | float(0)) }}',
                },
              ],
              'sequence': [
                {
                  'event': 'aure_permiso_auto',
                  'event_data': {'titulo': '{{ titulo }}', 'importe': "{{ '%.2f' | format(euros | float(0)) }} €"},
                },
                ..._finalScript('{{ true }}', 'Auré (dentro del límite)', 'limite'),
              ],
            },
          ],
          'default': [
            {
              'event': 'aure_permiso_solicitado',
              'event_data': {
                'id': '{{ solicitud }}',
                'titulo': '{{ titulo }}',
                'detalle': "{{ detalle | default('') }}",
                'importe':
                    "{{ ('%.2f' | format(euros | float(0))) ~ ' €' if euros | float(0) > 0 else (importe | default('') | string) }}",
                'categoria': '{{ cat }}',
                'metodo': "{{ metodo | default('') }}",
                'proveedor': "{{ proveedor | default('') }}",
                'origen': "{{ origen | default('') }}",
                'destino': "{{ destino | default('') }}",
                'hora': "{{ hora | default('') }}",
                'seguro': "{{ seguro | default(euros | float(0) > 0) }}",
                'clave': "{{ clave | default('') }}",
                'expira': '{{ (now() + timedelta(minutes=5)).isoformat() }}',
              },
            },
            {
              'repeat': {
                'sequence': [
                  {
                    'wait_for_trigger': [
                      {
                        'trigger': 'event',
                        'event_type': 'aure_permiso_respuesta'
                      },
                    ],
                    'timeout': '00:05:00',
                    'continue_on_timeout': true,
                  },
                ],
                'until': [
                  {
                    'condition': 'template',
                    'value_template':
                        '{{ wait.trigger is none or wait.trigger.event.data.id == solicitud }}',
                  },
                ],
              },
            },
            ..._finalScript(
              '{{ wait.trigger is not none and wait.trigger.event.data.aprobado | bool }}',
              "{{ wait.trigger.event.data.quien if wait.trigger is not none else '' }}",
              "{{ 'confirmado' if wait.trigger is not none else 'caducado' }}",
            ),
          ],
        },
      ],
    };

/// En casa: cuando el conductor o el repartidor está cerca, se dice y se enciende la entrada.
const Map<String, dynamic> _automatizacionPedidos = {
  'alias': 'Auré · Pedidos en casa',
  'description': 'Cuando un pedido (viaje, comida, compra) está cerca o ha llegado, avisa y enciende la luz de la '
      'entrada si es de noche. Haspeer lo cuenta con el evento aure_pedido. Creado por la app Auré.',
  'mode': 'queued',
  'triggers': [
    {'trigger': 'event', 'event_type': 'aure_pedido'},
  ],
  'actions': [
    {
      'variables': {
        'd': '{{ trigger.event.data }}',
        'estado': "{{ (trigger.event.data.estado | default('')) | lower }}",
      },
    },
    {
      'choose': [
        {
          'conditions': [
            {
              'condition': 'template',
              'value_template':
                  "{{ estado in ['cerca', 'llegando', 'llegado', 'en_puerta'] }}"
            },
          ],
          'sequence': [
            {
              'event': 'aure_aviso',
              'event_data': {
                'texto':
                    "{% set quien = d.proveedor | default('El pedido') %}{% if estado == 'llegado' or estado == 'en_puerta' %}{{ quien }} ya está en la puerta.{% else %}{{ quien }} llega en {{ d.llegada | default('un momento') }}.{% endif %}{% if d.matricula | default('') %} Matrícula {{ d.matricula }}.{% endif %}",
              },
            },
            {
              'if': [
                {
                  'condition': 'or',
                  'conditions': [
                    {'condition': 'sun', 'after': 'sunset'},
                    {'condition': 'sun', 'before': 'sunrise'},
                  ],
                },
              ],
              'then': [
                {
                  'action': 'light.turn_on',
                  'target': {
                    'entity_id':
                        "{{ (area_entities('entrada') + area_entities('recibidor') + area_entities('porche') + area_entities('jardin')) | select('match', 'light[.]') | list or 'none' }}",
                  },
                  'continue_on_error': true,
                },
              ],
            },
          ],
        },
        {
          'conditions': [
            {
              'condition': 'template',
              'value_template': "{{ estado in ['confirmado', 'en_camino'] }}"
            },
          ],
          'sequence': [
            {
              'event': 'aure_aviso',
              'event_data': {
                'texto':
                    "{{ d.titulo | default('Tu pedido') }}: {{ 'confirmado' if estado == 'confirmado' else 'en camino' }}{{ ', llega ' ~ d.llegada if d.llegada | default('') else '' }}.",
              },
            },
          ],
        },
      ],
    },
  ],
};
