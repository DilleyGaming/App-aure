import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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
  final FlutterSecureStorage _storage;

  Future<List<SolicitudIntegracion>> leer() async {
    try {
      final raw = await _storage.read(key: _clave);
      if (raw == null || raw.isEmpty) return [];
      final data = jsonDecode(raw);
      if (data is! List) return [];
      return [
        for (final item in data)
          if (item is Map) SolicitudIntegracion.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<SolicitudIntegracion> guardar({required String nombre, required String uso}) async {
    final ahora = DateTime.now();
    final solicitud = SolicitudIntegracion(
      id: '${ahora.microsecondsSinceEpoch}',
      nombre: nombre.trim(),
      uso: uso.trim(),
      creada: ahora,
    );
    final actuales = await leer();
    final nuevas = [solicitud, ...actuales].take(50).toList(growable: false);
    await _storage.write(key: _clave, value: jsonEncode(nuevas.map((e) => e.toJson()).toList()));
    return solicitud;
  }

  Future<void> marcarEnviada(String id) async {
    final actuales = await leer();
    final nuevas = [for (final item in actuales) if (item.id == id) item.marcarEnviada() else item];
    await _storage.write(key: _clave, value: jsonEncode(nuevas.map((e) => e.toJson()).toList()));
  }
}
