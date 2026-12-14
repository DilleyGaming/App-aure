import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../ha/ha_home.dart';

class SolicitudIntegracion {
  const SolicitudIntegracion({
    required this.id,
    required this.nombre,
    required this.uso,
    required this.creada,
    this.enviada = false,
  });

  final String id;
  final String nombre;
  final String uso;
  final DateTime creada;
  final bool enviada;

  Map<String, dynamic> toJson() => {
        'id': id,
        'nombre': nombre,
        'uso': uso,
        'creada': creada.toUtc().toIso8601String(),
        'enviada': enviada,
      };

  factory SolicitudIntegracion.fromJson(Map<String, dynamic> json) => SolicitudIntegracion(
        id: (json['id'] ?? '').toString(),
        nombre: (json['nombre'] ?? '').toString(),
        uso: (json['uso'] ?? '').toString(),
        creada: DateTime.tryParse((json['creada'] ?? '').toString()) ?? DateTime.now(),
        enviada: json['enviada'] == true,
      );

  SolicitudIntegracion marcarEnviada() => SolicitudIntegracion(
        id: id,
        nombre: nombre,
        uso: uso,
        creada: creada,
        enviada: true,
      );
}

/// Cola local duradera. Guardar no depende de la conexión de la casa.
///
/// El evento de Home Assistant no dispone de confirmación de recepción; por eso
/// la interfaz dice «guardada», nunca «recibida por soporte».
class SolicitudesConectaStore {
  SolicitudesConectaStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  static const _clave = 'aure_solicitudes_integracion_v1';
  static Future<int>? _sincronizacionEnCurso;
  final FlutterSecureStorage _storage;

  Future<List<SolicitudIntegracion>> leer() async {
    try {
      final raw = await _storage.read(key: _clave);
      if (raw == null || raw.isEmpty) return [];
      final data = jsonDecode(raw);
      if (data is! List) return [];
      final limite = DateTime.now().subtract(const Duration(days: 30));
      final todas = [
        for (final item in data)
          if (item is Map) SolicitudIntegracion.fromJson(Map<String, dynamic>.from(item)),
      ];
      final vigentes = todas.where((item) => item.creada.isAfter(limite)).take(50).toList(growable: false);
      if (vigentes.length != todas.length) await _escribir(vigentes);
      return vigentes;
    } catch (_) {
      return [];
    }
  }

  Future<SolicitudIntegracion> guardar({required String nombre, required String uso}) async {
    final ahora = DateTime.now();
    final nombreSeguro = _limpiar(nombre, 100);
    final usoSeguro = _limpiar(uso, 1200);
    if (nombreSeguro.isEmpty) throw const FormatException('nombre vacío');
    final solicitud = SolicitudIntegracion(
      id: '${ahora.microsecondsSinceEpoch}',
      nombre: nombreSeguro,
      uso: usoSeguro,
      creada: ahora,
    );
    final actuales = await leer();
    final nuevas = [solicitud, ...actuales].take(50).toList(growable: false);
    await _escribir(nuevas);
    return solicitud;
  }

  Future<void> marcarEnviada(String id) async {
    final actuales = await leer();
    final nuevas = [for (final item in actuales) if (item.id == id) item.marcarEnviada() else item];
    await _escribir(nuevas);
  }

  /// Entrega las solicitudes pendientes al bus de la casa, una a una y con ACK.
  /// Los IDs son estables para que el receptor pueda hacer el consumo idempotente.
  Future<int> sincronizar(HaHome home) {
    final actual = _sincronizacionEnCurso;
    if (actual != null) return actual;
    final tarea = _sincronizar(home);
    _sincronizacionEnCurso = tarea;
    return tarea.whenComplete(() => _sincronizacionEnCurso = null);
  }

  Future<int> _sincronizar(HaHome home) async {
    if (!home.esAdmin || home.status != HaStatus.connected) return 0;
    var entregadas = 0;
    for (final solicitud in (await leer()).where((s) => !s.enviada)) {
      final ok = await home.lanzarEventoConfirmado('aure_solicitud_integracion', {
        'id': solicitud.id,
        'servicio': solicitud.nombre,
        'uso': solicitud.uso,
        'persona': home.usuarioNombre ?? '',
        'creada': solicitud.creada.toUtc().toIso8601String(),
        'version': 1,
      });
      if (!ok) break;
      await marcarEnviada(solicitud.id);
      entregadas++;
    }
    return entregadas;
  }

  Future<void> _escribir(List<SolicitudIntegracion> solicitudes) =>
      _storage.write(key: _clave, value: jsonEncode(solicitudes.map((e) => e.toJson()).toList()));

  static String _limpiar(String valor, int maximo) {
    final limpio = valor.replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]'), '').trim();
    return limpio.length <= maximo ? limpio : limpio.substring(0, maximo);
  }
}
