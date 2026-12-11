import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Una costumbre detectada: la misma orden, casi a la misma hora, varios días.
class Costumbre {
  const Costumbre(this.orden, this.hora, this.minuto, this.dias);

  final String orden;
  final int hora;
  final int minuto;

  /// En cuántos días distintos se ha repetido.
  final int dias;

  String get horaTexto => '${hora.toString().padLeft(2, '0')}:${minuto.toString().padLeft(2, '0')}';
}

/// Auré se fija en lo que le pides y a qué hora. Si algo se repite (por ejemplo, apagar la tele
/// sobre las 00:30 varias noches), propone hacerlo ella sola cada día.
class Costumbres {
  Costumbres._();

  static const _almacen = FlutterSecureStorage();
  static const _clave = 'costumbres_ordenes';
  static const _claveVistas = 'costumbres_vistas';
  static const _claveDia = 'costumbres_ultimo_dia';

  static String _limpia(String orden) =>
      orden.toLowerCase().replaceAll(RegExp(r'[¿?¡!.,;]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Apunta una orden que se ha hecho bien ahora mismo.
  static Future<void> anotar(String orden) async {
    final o = _limpia(orden);
    if (o.isEmpty || o.split(' ').length < 2) return;
    try {
      final lista = await _leer();
      lista.add({'o': o, 't': DateTime.now().millisecondsSinceEpoch});
      // Solo las últimas tres semanas y como mucho 400 órdenes.
      final limite = DateTime.now().subtract(const Duration(days: 21)).millisecondsSinceEpoch;
      lista.removeWhere((x) => (x['t'] as int? ?? 0) < limite);
      while (lista.length > 400) {
        lista.removeAt(0);
      }
      await _almacen.write(key: _clave, value: jsonEncode(lista));
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> _leer() async {
    try {
      final crudo = await _almacen.read(key: _clave);
      if (crudo == null) return [];
      return (jsonDecode(crudo) as List).map((x) => Map<String, dynamic>.from(x as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Set<String>> _vistas() async {
    try {
      final crudo = await _almacen.read(key: _claveVistas);
      if (crudo == null) return {};
      return (jsonDecode(crudo) as List).map((x) => x.toString()).toSet();
    } catch (_) {
      return {};
    }
  }

  /// Una costumbre nueva para proponer (como mucho una al día), o null.
  static Future<Costumbre?> sugerencia() async {
    final hoy = DateTime.now().toIso8601String().substring(0, 10);
    if (await _almacen.read(key: _claveDia) == hoy) return null;
    final vistas = await _vistas();
    final porOrden = <String, List<DateTime>>{};
    for (final x in await _leer()) {
      final o = x['o'] as String?;
      final t = x['t'] as int?;
      if (o == null || t == null || vistas.contains(o)) continue;
      porOrden.putIfAbsent(o, () => []).add(DateTime.fromMillisecondsSinceEpoch(t));
    }
    Costumbre? mejor;
    porOrden.forEach((orden, veces) {
      for (final centro in veces) {
        final c = centro.hour * 60 + centro.minute;
        final cerca = veces.where((v) => ((v.hour * 60 + v.minute) - c).abs() <= 30).toList();
        final dias = cerca.map((v) => '${v.year}-${v.month}-${v.day}').toSet().length;
        if (dias < 3) continue;
        final minutos = cerca.map((v) => v.hour * 60 + v.minute).toList()..sort();
        var mediana = minutos[minutos.length ~/ 2];
        mediana = (mediana / 5).round() * 5 % (24 * 60);
        if (mejor == null || dias > mejor!.dias) {
          mejor = Costumbre(orden, mediana ~/ 60, mediana % 60, dias);
        }
      }
    });
    return mejor;
  }

  /// Ya se ha propuesto (aceptada o no): no se vuelve a proponer.
  static Future<void> marcarVista(String orden) async {
    final vistas = await _vistas()..add(orden);
    await _almacen.write(key: _claveVistas, value: jsonEncode(vistas.toList()));
    await _almacen.write(key: _claveDia, value: DateTime.now().toIso8601String().substring(0, 10));
  }
}
