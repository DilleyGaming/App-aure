import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Lo que más usas a cada hora del día, para ponerlo arriba en el inicio.
/// Por la mañana sube la luz; por la noche, la tele.
class Uso {
  Uso._();

  static final Uso i = Uso._();

  static const _almacen = FlutterSecureStorage();
  static const _clave = 'uso_por_franja';

  /// franja → (aparato → puntos)
  Map<String, Map<String, double>> _puntos = {};
  bool _cargado = false;
  DateTime _ultimoGuardado = DateTime(2000);

  static String franja([DateTime? cuando]) {
    final h = (cuando ?? DateTime.now()).hour;
    if (h < 6) return 'madrugada';
    if (h < 12) return 'manana';
    if (h < 16) return 'mediodia';
    if (h < 20) return 'tarde';
    return 'noche';
  }

  Future<void> cargar() async {
    if (_cargado) return;
    _cargado = true;
    try {
      final crudo = await _almacen.read(key: _clave);
      if (crudo == null) return;
      final m = jsonDecode(crudo) as Map<String, dynamic>;
      _puntos = m.map((f, v) => MapEntry(
            f,
            (v as Map<String, dynamic>).map((k, p) => MapEntry(k, (p as num).toDouble())),
          ));
    } catch (_) {}
  }

  static const _ignorar = {'remote', 'input_boolean', 'input_text', 'input_datetime', 'script', 'automation', 'todo', 'tts', 'notify'};

  /// Apunta que se ha usado un aparato ahora.
  void anotar(String entidad) {
    final dominio = entidad.split('.').first;
    if (_ignorar.contains(dominio) || !entidad.contains('.')) return;
    final f = franja();
    final mapa = _puntos.putIfAbsent(f, () => {});
    // Lo antiguo pesa cada vez menos, para que se adapte si cambian tus costumbres.
    mapa.updateAll((_, v) => v * 0.97);
    mapa[entidad] = (mapa[entidad] ?? 0) + 1;
    mapa.removeWhere((_, v) => v < 0.2);
    if (DateTime.now().difference(_ultimoGuardado) > const Duration(seconds: 20)) {
      _ultimoGuardado = DateTime.now();
      _almacen.write(key: _clave, value: jsonEncode(_puntos)).catchError((_) {});
    }
  }

  /// Los aparatos que sueles usar a esta hora (como mucho [cuantos]).
  List<String> paraAhora({int cuantos = 4}) {
    final mapa = _puntos[franja()] ?? const {};
    final lista = mapa.entries.where((e) => e.value >= 2).toList()..sort((a, b) => b.value.compareTo(a.value));
    return lista.take(cuantos).map((e) => e.key).toList();
  }
}
