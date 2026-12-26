import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ha/ha_home.dart';

class _Local {
  double? nivel;
  Color? color;
  double? kelvin;

  /// Apertura pedida a una cortina o puerta (0-1).
  double? abierta;
  DateTime hasta = DateTime.now();
}

/// Lo que se está tocando ahora mismo. La imagen responde al dedo al instante
/// y, cuando la casa contesta, manda lo que diga la casa.
class Vivo extends ChangeNotifier {
  Vivo._();

  static final Vivo i = Vivo._();
  final Map<String, _Local> _locales = {};
  final Map<String, DateTime> _enviado = {};
  final Map<String, Timer> _espera = {};

  _Local? _de(String id) {
    final l = _locales[id];
    if (l == null) return null;
    if (DateTime.now().isAfter(l.hasta)) {
      _locales.remove(id);
      return null;
    }
    return l;
  }

  final Map<String, (bool, DateTime)> _pendientes = {};

  /// Se ha pedido encender o apagar y la casa aún no lo ha confirmado.
  bool? pendiente(String id) {
    final p = _pendientes[id];
    if (p == null) return null;
    if (DateTime.now().isAfter(p.$2)) {
      _pendientes.remove(id);
      return null;
    }
    return p.$1;
  }

  /// La tele tarda unos segundos en arrancar: mientras, se enseña ya como se ha pedido.
  /// Si en ese tiempo no obedece, se vuelve a enseñar lo que diga ella.
  void esperar(String id, bool si, {Duration tiempo = const Duration(seconds: 9)}) {
    _pendientes[id] = (si, DateTime.now().add(tiempo));
    _espera['p$id']?.cancel();
    _espera['p$id'] = Timer(tiempo + const Duration(milliseconds: 100), notifyListeners);
    notifyListeners();
  }

  void olvidar(String id) {
    _pendientes.remove(id);
    notifyListeners();
  }

  double nivel(HaEntity e) => _de(e.id)?.nivel ?? e.brightness;

  bool encendida(HaEntity e) => nivel(e) > 0.01;

  /// Cuánto está abierta una cortina, persiana o puerta (0-1).
  double abierta(HaEntity e) {
    final l = _de(e.id)?.abierta;
    if (l != null) return l;
    final p = e.attributes['current_position'];
    if (p is num) return (p / 100).clamp(0.0, 1.0).toDouble();
    return const {'closed', 'closing'}.contains(e.state) ? 0 : 1;
  }

  double cerrado(HaEntity? e) => e == null || e.state == 'unavailable' ? 0 : 1 - abierta(e);

  static bool conPosicion(HaEntity e) => ((e.attributes['supported_features'] as num?)?.toInt() ?? 0) & 4 != 0;

  /// Mueve una cortina o puerta. Las que no saben quedarse a medias, se abren o se cierran del todo.
  void mover(HaHome home, HaEntity e, double v, {bool fin = true}) {
    final fina = conPosicion(e);
    final n = fina ? (v < .03 ? 0.0 : v > .97 ? 1.0 : v) : (v < .5 ? 0.0 : 1.0);
    _apuntar(e.id, abierta: n);
    if (!fin) return;
    unawaited(() async {
      final bien = fina && n > 0 && n < 1
          ? await home.service('cover', 'set_cover_position', {'entity_id': e.id, 'position': (n * 100).round()})
          : await home.service('cover', n == 0 ? 'close_cover' : 'open_cover', {'entity_id': e.id});
      if (!bien) {
        _locales.remove(e.id);
        notifyListeners();
      }
    }());
  }

  /// Color de la luz para enseñarlo en los mandos.
  Color color(HaEntity e) {
    final l = _de(e.id);
    if (l?.color != null) return l!.color!;
    if (l?.kelvin != null) return _blanco(l!.kelvin!);
    final k = e.attributes['color_temp_kelvin'];
    if (e.attributes['color_mode'] == 'color_temp' && k is num) return _blanco(k.toDouble());
    return e.rgb ?? const Color(0xFFFFC98A);
  }

  static Color _blanco(double k) {
    final u = ((k - 2000) / 4500).clamp(0.0, 1.0);
    return u < 0.5
        ? Color.lerp(const Color(0xFFFFB765), const Color(0xFFFFE6C8), u * 2)!
        : Color.lerp(const Color(0xFFFFE6C8), const Color(0xFFE6EEFF), u * 2 - 1)!;
  }

  /// Cómo tiñe esa luz la habitación (en luz lineal).
  static List<double> tinte(Color c) {
    final r = math.pow(c.r, 2.2).toDouble(), g = math.pow(c.g, 2.2).toDouble(), b = math.pow(c.b, 2.2).toDouble();
    final maximo = math.max(r, math.max(g, b)), minimo = math.min(r, math.min(g, b));
    final sat = maximo <= 0 ? 0.0 : 1 - minimo / maximo;
    final m = (1.12 + 0.55 * sat) / math.max(0.001, maximo);
    return [math.max(0.045, r * m), math.max(0.045, g * m), math.max(0.045, b * m)];
  }

  void _apuntar(String id, {double? nivel, Color? color, double? kelvin, double? abierta}) {
    final l = _de(id) ?? _Local();
    if (nivel != null) l.nivel = nivel;
    if (abierta != null) l.abierta = abierta;
    if (color != null) {
      l.color = color;
      l.kelvin = null;
    }
    if (kelvin != null) {
      l.kelvin = kelvin;
      l.color = null;
    }
    l.hasta = DateTime.now().add(const Duration(milliseconds: 3500));
    _locales[id] = l;
    notifyListeners();
    _espera[id]?.cancel();
    _espera[id] = Timer(const Duration(milliseconds: 3600), notifyListeners);
  }

  bool _toca(String id, bool fin) {
    final antes = _enviado[id];
    if (!fin && antes != null && DateTime.now().difference(antes) < const Duration(milliseconds: 280)) return false;
    _enviado[id] = DateTime.now();
    return true;
  }

  /// Si la casa no obedece, se vuelve a lo que hay de verdad.
  Future<void> _mandar(HaHome home, String id, String servicio, Map<String, dynamic> datos) async {
    final bien = await home.service('light', servicio, {'entity_id': id, ...datos});
    if (!bien) {
      _locales.remove(id);
      notifyListeners();
    }
  }

  void brillo(HaHome home, HaEntity e, double v, {bool fin = true}) {
    final n = v < 0.03 ? 0.0 : v.clamp(0.0, 1.0).toDouble();
    _apuntar(e.id, nivel: n);
    if (!_toca(e.id, fin)) return;
    if (n == 0) {
      unawaited(_mandar(home, e.id, 'turn_off', const {}));
    } else {
      unawaited(_mandar(home, e.id, 'turn_on', {'brightness_pct': (n * 100).round().clamp(1, 100)}));
    }
  }

  void alternar(HaHome home, HaEntity e) {
    final si = !encendida(e);
    final antes = e.attributes['brightness'];
    _apuntar(e.id, nivel: si ? (antes is num && antes > 5 ? antes / 255 : 0.75) : 0);
    unawaited(_mandar(home, e.id, si ? 'turn_on' : 'turn_off', const {}));
  }

  void tono(HaHome home, HaEntity e, double h, double s, {bool fin = true}) {
    _apuntar(e.id, color: HSVColor.fromAHSV(1, h % 360, s, 1).toColor(), nivel: encendida(e) ? null : 0.7);
    if (!_toca(e.id, fin)) return;
    unawaited(_mandar(home, e.id, 'turn_on', {
      'hs_color': [(h % 360).roundToDouble(), (s * 100).roundToDouble()],
    }));
  }

  void blanco(HaHome home, HaEntity e, double kelvin) {
    final minK = (e.attributes['min_color_temp_kelvin'] as num?)?.toDouble() ?? 2200;
    final maxK = (e.attributes['max_color_temp_kelvin'] as num?)?.toDouble() ?? 6500;
    final k = kelvin.clamp(minK, maxK).toDouble();
    _apuntar(e.id, kelvin: k, nivel: encendida(e) ? null : 0.7);
    unawaited(_mandar(home, e.id, 'turn_on', {'color_temp_kelvin': k.round()}));
  }
}
