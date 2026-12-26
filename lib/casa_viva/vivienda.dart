import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../ha/ha_home.dart';
import '../i18n.dart';
import 'paquete.dart';

/// Qué enciende cada capa de luz de la imagen de una habitación.
/// `cielo` es la luz que entra por las ventanas: de noche se queda en azul muy tenue.
enum TipoCapa { dia, noche, cielo, ambiente, luz, tele, aire, fuego, aparato }

class CapaLuz {
  CapaLuz.de(Map<String, dynamic> m)
      : img = m['img'] as String,
        tipo = TipoCapa.values.byName(m['tipo'] as String),
        esc = (m['esc'] as num).toDouble(),
        entidad = m['entidad'] as String?,
        nombre = m['nombre'] as String?,
        fuerza = (m['fuerza'] as num?)?.toDouble() ?? 1,
        minimo = (m['minimo'] as num?)?.toDouble() ?? 0,
        tapada = m['tapada'] as String?,
        escTapada = (m['escTapada'] as num?)?.toDouble() ?? 1,
        agua = m['agua'] == true,
        miembros = (m['miembros'] as num?)?.toInt() ?? 0,
        muestra = Map<String, dynamic>.from(m['muestra'] as Map? ?? const {}),
        noche = _lista(m['noche'], const [.10, .155, .34]),
        tinte = _lista(m['tinte'], const [1, 1, 1]),
        base = _lista(m['base'], const [1, 1, 1]);

  static List<double> _lista(dynamic v, List<double> siNo) =>
      v is List ? [for (final x in v) (x as num).toDouble()] : siNo;

  final String img;
  final TipoCapa tipo;

  /// La imagen guarda la raíz de la luz entre 0 y 1; esto la devuelve a su escala.
  final double esc;
  final String? entidad;
  final String? nombre;
  final double fuerza;
  final double minimo;
  final List<double> tinte;

  /// Color con el que ya se dibujó la lámpara (para poder cambiarlo por otro).
  final List<double> base;

  /// La misma luz con las cortinas (o la puerta) cerradas: solo la parte de la imagen que cambia.
  final String? tapada;
  final double escTapada;

  /// Color de la luz del cielo de noche (en `cielo`).
  final List<double> noche;

  /// Solo en la casa de muestra: cuántos focos lleva el grupo y cómo empieza.
  final int miembros;

  /// La luz de una piscina o un jacuzzi.
  final bool agua;
  final Map<String, dynamic> muestra;

  bool get controlable => entidad != null;
}

/// Algo que se cierra delante de la imagen: cortinas (`lados`), una puerta de garaje (`sube`) o un portón (`lado`).
class Tapa {
  Tapa.de(Map<String, dynamic> m)
      : entidad = m['entidad'] as String,
        modo = m['modo'] as String,
        rect = _rect(m['rect'] as List);

  final String entidad;
  final String modo;
  final Rect rect;
}

Rect _rect(List<dynamic> r) =>
    Rect.fromLTWH((r[0] as num).toDouble(), (r[1] as num).toDouble(), (r[2] as num).toDouble(), (r[3] as num).toDouble());

class PuntoVivo {
  const PuntoVivo(this.entidad, this.x, this.y);

  final String entidad;
  final double x;
  final double y;
}

class Estancia {
  Estancia.de(Map<String, dynamic> m, this.aspecto)
      : id = m['id'] as String,
        capas = [for (final c in m['capas'] as List) CapaLuz.de(Map<String, dynamic>.from(c as Map))],
        focoX = ((m['foco'] as List)[0] as num).toDouble(),
        focoY = ((m['foco'] as List)[1] as num).toDouble(),
        calor = m['calor'] is List ? Offset(((m['calor'] as List)[0] as num).toDouble(), ((m['calor'] as List)[1] as num).toDouble()) : null,
        pantalla = m['pantalla'] is List ? _rect(m['pantalla'] as List) : null,
        planta = m['planta'] as String?,
        titulo = m['titulo'] as String?,
        tapas = [for (final x in (m['tapas'] as List? ?? const [])) Tapa.de(Map<String, dynamic>.from(x as Map))],
        zonaTapada = m['zonaTapada'] is List ? _rect(m['zonaTapada'] as List) : null,
        oscurece = (m['oscurece'] as num?)?.toDouble() ?? 0,
        agua = m['agua'] is List && (m['agua'] as List).length == 11 ? [for (final x in m['agua'] as List) (x as num).toDouble()] : null,
        muestra = [for (final x in (m['muestra'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)],
        puntos = [
          for (final p in (m['puntos'] as List? ?? const []))
            PuntoVivo((p as List)[0] as String, (p[1] as num).toDouble(), (p[2] as num).toDouble()),
        ];

  final String id;
  final double aspecto;
  final List<CapaLuz> capas;
  final double focoX;
  final double focoY;
  final Offset? calor;

  /// Dónde está la pantalla de la tele en la imagen (0-1), para enseñar qué hay puesto.
  final Rect? pantalla;
  final List<PuntoVivo> puntos;

  /// Zona o planta de la casa (`exterior`, `primera`, `baja`, `sotano`…).
  final String? planta;

  /// Nombre propio, si no vale el de siempre ("Suite de Lucía").
  final String? titulo;

  final List<Tapa> tapas;

  /// Parte de la imagen que ocupan las capas [CapaLuz.tapada].
  final Rect? zonaTapada;

  /// Cuánta luz del día quita tenerlo todo cerrado (0-1).
  final double oscurece;

  /// Agua que se mueve: cómo pasar de la imagen a su superficie (9 números) y sus metros de ancho y fondo.
  final List<double>? agua;

  /// Aparatos de más en la casa de muestra (clima, cámaras, cerraduras…).
  final List<Map<String, dynamic>> muestra;

  bool get conTapa => tapas.isNotEmpty && zonaTapada != null && capas.every((c) => c.tapada != null);

  String get nombre => titulo ?? t('estancia.$id');

  Iterable<CapaLuz> get mandos => capas.where((c) => c.controlable);
  Iterable<CapaLuz> get luces => capas.where((c) => c.tipo == TipoCapa.luz);

  /// Parte de la imagen que llena un hueco de [w] x [h] sin deformarla.
  Rect corte(double w, double h, {double zoom = 1}) {
    final hueco = w / math.max(1, h);
    var rw = 1.0, rh = 1.0;
    if (hueco > aspecto) {
      rh = aspecto / hueco;
    } else {
      rw = hueco / aspecto;
    }
    rw /= zoom;
    rh /= zoom;
    return Rect.fromLTWH(
      (focoX - rw / 2).clamp(0.0, 1 - rw).toDouble(),
      (focoY - rh / 2).clamp(0.0, 1 - rh).toDouble(),
      rw,
      rh,
    );
  }
}

/// Las habitaciones dibujadas de una casa concreta. La app es la misma para todos;
/// lo que cambia de una casa a otra es solo este paquete.
class Vivienda {
  Vivienda.de(Map<String, dynamic> m)
      : id = m['id'] as String,
        claves = [for (final c in m['claves'] as List) c as String],
        plantas = [for (final c in (m['plantas'] as List? ?? const [])) c as String],
        estancias = [
          for (final e in m['estancias'] as List)
            Estancia.de(Map<String, dynamic>.from(e as Map), (m['aspecto'] as num).toDouble()),
        ];

  final String id;
  final List<String> claves;

  /// Plantas o zonas, en el orden en que se enseñan. Vacío en un piso.
  final List<String> plantas;

  /// Una casa con plantas se recorre por ellas.
  bool get grande => plantas.length > 1;

  static String nombrePlanta(String id) {
    final n = t('planta.$id');
    return n == 'planta.$id' ? id : n;
  }

  List<Estancia> enPlanta(HaHome home, String planta) => [for (final e in visibles(home)) if (e.planta == planta) e];

  final List<Estancia> estancias;

  /// Las que esta persona puede ver (un invitado solo ve las suyas).
  List<Estancia> visibles(HaHome home) {
    final solo = home.soloAreas;
    if (solo == null) return estancias;
    return [
      for (final e in estancias)
        if (e.mandos.any((c) => solo.contains(home.areaOf(c.entidad!)))) e,
    ];
  }

  Estancia? deArea(HaHome home, String? areaId) {
    if (areaId == null) return null;
    for (final e in estancias) {
      for (final c in e.mandos) {
        if (home.areaOf(c.entidad!) == areaId) return e;
      }
    }
    return null;
  }

  String? areaDe(HaHome home, Estancia e) {
    for (final c in e.mandos) {
      final a = home.areaOf(c.entidad!);
      if (a != null) return a;
    }
    return null;
  }
}

class Viviendas extends ChangeNotifier {
  Viviendas._();

  static final Viviendas i = Viviendas._();

  /// Las de muestra, que van dentro de la app.
  List<Vivienda> _serie = const [];

  /// La de la casa conectada, traída de su Home Assistant.
  PaqueteCasa? _propia;

  /// Sube cada vez que cambia [_propia], para rehacer las pantallas.
  int vez = 0;

  List<Vivienda> get todas => [if (_propia != null) _propia!.vivienda, ..._serie];

  Uint8List? imagen(String img) => _propia?.imagenes[img];

  Future<void> cargar() async {
    try {
      final crudo = await rootBundle.loadString('assets/casa/viviendas.json');
      _serie = [for (final v in jsonDecode(crudo) as List) Vivienda.de(Map<String, dynamic>.from(v as Map))];
      notifyListeners();
    } catch (e) {
      debugPrint('Sin habitaciones dibujadas: $e');
    }
  }

  void poner(PaqueteCasa? p) {
    if (p?.huella == _propia?.huella) return;
    _propia = p;
    vez++;
    notifyListeners();
  }

  /// Prepara las habitaciones de una casa: enseña la copia guardada y mira si hay otra más nueva.
  /// Solo se espera (poco) la primera vez, cuando aún no hay copia.
  Future<void> abrir(HaHome home) async {
    final turno = ++_turno;
    final guardado = PaqueteCasa.guardado(home);
    poner(guardado);
    final buscar = () async {
      try {
        final r = await PaqueteCasa.traer(home);
        if (turno != _turno) return;
        if (r.quitar) poner(null);
        if (r.nuevo != null) poner(r.nuevo);
      } catch (e) {
        debugPrint('No se trae la casa: $e');
      }
    }();
    if (home.status == HaStatus.connected) {
      if (guardado == null) await buscar.timeout(const Duration(seconds: 5), onTimeout: () {});
      return;
    }
    // Sin conexión al abrir: se vuelve a mirar en cuanto la casa responda.
    void alConectar() {
      if (turno == _turno && home.status != HaStatus.connected) return;
      home.removeListener(alConectar);
      if (turno == _turno) unawaited(abrir(home));
    }

    home.addListener(alConectar);
  }

  /// Al salir de la casa o entrar en una de muestra.
  void cerrar() {
    _turno++;
    poner(null);
  }

  int _turno = 0;

  Vivienda? porId(String id) {
    for (final v in todas) {
      if (v.id == id) return v;
    }
    return null;
  }

  /// La vivienda dibujada que corresponde a la casa conectada, si la hay.
  Vivienda? para(HaHome home) {
    for (final v in todas) {
      if (v.claves.any(home.entities.containsKey) && v.visibles(home).isNotEmpty) return v;
    }
    return null;
  }
}

/// Luz natural: 1 de día, 0 de noche, y cuánto dorado hay al amanecer y al atardecer.
({double dia, double oro}) luzNatural(HaHome home, [DateTime? ahora]) {
  double suave(double a, double b, double x) {
    final u = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return u * u * (3 - 2 * u);
  }

  final altura = home.entities['sun.sun']?.attributes['elevation'];
  if (altura is num) {
    final dia = suave(-6, 9, altura.toDouble());
    return (dia: dia, oro: dia * (1 - suave(5, 20, altura.toDouble())));
  }
  final d = ahora ?? DateTime.now();
  final h = d.hour + d.minute / 60;
  final dia = suave(7.4, 9.4, h) * (1 - suave(17.2, 19.4, h));
  return (dia: dia, oro: dia * (1 - suave(8.6, 11, h) * (1 - suave(15.4, 18, h))));
}

/// La casa de muestra de una vivienda dibujada: con sus luces, sus grupos de focos y el resto de aparatos.
CasaDeMuestra casaDeMuestra(Vivienda v) => CasaDeMuestra(
      v.id,
      [
        for (final e in v.estancias) (e.id, e.nombre, [for (final c in e.mandos) (c.entidad!, c.nombre == null ? e.nombre : t(c.nombre!))]),
      ],
      extras: [
        for (final e in v.estancias)
          for (final x in e.muestra) {...x, 'area': e.id},
      ],
      inicio: {
        for (final e in v.estancias)
          for (final c in e.mandos)
            if (c.muestra.isNotEmpty) c.entidad!: c.muestra,
      },
      focos: {
        for (final e in v.estancias)
          for (final c in e.mandos)
            if (c.miembros > 1) c.entidad!: c.miembros,
      },
    );

/// Entrar en la casa de muestra sin salir de la tuya, y volver.
class Muestra {
  Muestra._();

  static void Function(String id)? abrir;

  /// Solo si hay una casa de verdad esperando detrás.
  static VoidCallback? volver;
}
