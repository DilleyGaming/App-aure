import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../acento.dart';
import '../ha/ha_home.dart';
import '../reposo.dart';
import 'mandos.dart';
import 'vivienda.dart';
import 'vivo.dart';

/// Imágenes de las habitaciones ya abiertas y el programa que suma sus luces.
class Capas extends ChangeNotifier {
  Capas._();

  static final Capas i = Capas._();
  static const _maximo = 5;

  /// Texturas grandes abiertas como mucho: una villa tiene más capas por estancia que un piso.
  static const _maxTexturas = 36;

  ui.FragmentProgram? programa;

  /// El mismo motor con hasta diez capas, para las estancias con muchas luces.
  ui.FragmentProgram? programaGrande;
  ui.Image? negra;
  final Map<String, List<ui.Image>> _grandes = {};
  final Map<String, List<ui.Image>> _minis = {};
  final Set<String> _cargando = {};
  final List<String> _orden = [];
  Future<void>? _arranque;

  Future<void> preparar() => _arranque ??= _preparar();

  /// Dibujo sencillo, sin motor de luz (para móviles que no lo aguanten).
  bool sencillo = const bool.fromEnvironment('SENCILLO');
  Timer? _aSalvo;

  File get _marca => File('${Directory.systemTemp.path}/aure_motor_de_luz');

  /// Se llama al dibujar por primera vez con el motor de luz. Si la app se cerrase de golpe en
  /// ese momento, la marca se queda y la próxima vez se abre con el dibujo sencillo.
  void estrenar() {
    if (_aSalvo != null) return;
    try {
      _marca.writeAsStringSync('1');
    } catch (_) {}
    _aSalvo = Timer(const Duration(seconds: 6), () {
      try {
        if (_marca.existsSync()) _marca.deleteSync();
      } catch (_) {}
    });
  }

  Future<void> _preparar() async {
    try {
      if (_marca.existsSync()) sencillo = true;
    } catch (_) {}
    try {
      if (!sencillo) {
        programa = await ui.FragmentProgram.fromAsset('shaders/estancia.frag');
        programaGrande = await ui.FragmentProgram.fromAsset('shaders/estancia_grande.frag');
      }
      final g = ui.PictureRecorder();
      Canvas(g).drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint()..color = Colors.black);
      negra = await g.endRecording().toImage(2, 2);
    } catch (e) {
      debugPrint('Sin motor de luz: $e');
    }
    notifyListeners();
  }

  List<ui.Image>? de(Estancia e, bool mini) => (mini ? _minis : _grandes)[e.capas.first.img] ?? _minis[e.capas.first.img];

  bool lista(Estancia e, bool mini) => (mini ? _minis : _grandes).containsKey(e.capas.first.img);

  Future<void> pedir(Estancia e, {bool mini = false}) async {
    await preparar();
    final clave = e.capas.first.img;
    final mapa = mini ? _minis : _grandes;
    if (!mini) {
      _orden.remove(clave);
      _orden.add(clave);
    }
    if (mapa.containsKey(clave) || !_cargando.add('$mini$clave')) return;
    try {
      // Primero las capas abiertas y, detrás, las mismas con las cortinas cerradas.
      final imagenes = await Future.wait([
        for (final c in e.capas) _abrir(c.img, mini ? (e.planta == null ? 300 : 260) : null),
        if (e.conTapa)
          for (final c in e.capas) _abrir(c.tapada!, mini ? math.max(48, (260 * e.zonaTapada!.width).round()) : null),
      ]);
      mapa[clave] = imagenes;
      // Solo se guardan las últimas: las demás se vuelven a abrir si hacen falta.
      int abiertas() => _grandes.values.fold(0, (n, x) => n + x.length);
      while (!mini && (_orden.length > _maximo || (_orden.length > 2 && abiertas() > _maxTexturas))) {
        final vieja = _orden.removeAt(0);
        final fuera = _grandes.remove(vieja);
        if (fuera != null) {
          Timer(const Duration(seconds: 2), () {
            for (final x in fuera) {
              x.dispose();
            }
          });
        }
      }
      notifyListeners();
    } catch (err) {
      debugPrint('No se abre $clave: $err');
    } finally {
      _cargando.remove('$mini$clave');
    }
  }

  final Set<String> _adelantadas = {};

  /// Prepara las miniaturas de una casa grande con calma, de una en una, para que su plano salga ya hecho.
  Future<void> adelantar(Vivienda v) async {
    if (!_adelantadas.add(v.id)) return;
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    for (final e in v.estancias) {
      await pedir(e, mini: true);
    }
  }

  Future<ui.Image> _abrir(String img, int? ancho) async {
    final bytes = Viviendas.i.imagen(img) ?? (await rootBundle.load('assets/casa/$img.jpg')).buffer.asUint8List();
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: ancho);
    return (await codec.getNextFrame()).image;
  }
}

/// Una habitación de la casa con la luz que tiene ahora mismo.
class EstanciaViva extends StatefulWidget {
  const EstanciaViva({
    super.key,
    required this.home,
    required this.estancia,
    this.mini = false,
    this.brillo = 1,
    this.fundido = 1,
    this.deriva = false,
  });

  final HaHome home;
  final Estancia estancia;
  final bool mini;
  final double brillo;

  /// Altura (0-1) a partir de la que la imagen se funde con el fondo.
  final double fundido;

  /// Movimiento de cámara muy lento.
  final bool deriva;

  @override
  State<EstanciaViva> createState() => _EstanciaVivaState();
}

class _EstanciaVivaState extends State<EstanciaViva> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _pinta = ValueNotifier<int>(0);
  late List<List<double>> _peso = _ceros();

  List<List<double>> _ceros() => [for (var i = 0; i < math.max(4, widget.estancia.capas.length); i++) <double>[0, 0, 0]];

  /// Cuánto está echada cada cortina o puerta (0 abierta, 1 cerrada).
  List<double>? _tapado;
  double _ondas = 0;
  double _aire = 0;
  double _t = 0;
  Duration _ultimo = Duration.zero;
  Timer? _reloj;
  AppLifecycleListener? _vuelta;
  bool _primera = true;
  ui.FragmentShader? _sombra;
  ui.FragmentShader? _sombraTapada;

  /// Con la luz quieta se dibuja esta copia ya hecha: no se recalcula nada en cada fotograma.
  ui.Image? _copia;
  bool _parada = false;
  double _densidad = 1;

  void _tirarCopia() {
    _copia?.dispose();
    _copia = null;
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tic);
    widget.home.addListener(_mover);
    Vivo.i.addListener(_mover);
    Capas.i.addListener(_mover);
    Reposo.i.addListener(_mover);
    // Al volver a la app se rehace la imagen, con la hora y las luces de ese momento.
    _vuelta = AppLifecycleListener(onResume: _mover);
    // La luz del día cambia despacio: basta con mirarla cada minuto.
    _reloj = Timer.periodic(const Duration(minutes: 1), (_) => _mover());
    unawaited(Capas.i.pedir(widget.estancia, mini: true));
    if (!widget.mini) unawaited(Capas.i.pedir(widget.estancia));
    _mover();
  }

  @override
  void didUpdateWidget(EstanciaViva viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.home != widget.home) {
      viejo.home.removeListener(_mover);
      widget.home.addListener(_mover);
    }
    if (viejo.estancia != widget.estancia) {
      _peso = _ceros();
      _tapado = null;
      _sombra?.dispose();
      _sombra = null;
      _sombraTapada?.dispose();
      _sombraTapada = null;
      unawaited(Capas.i.pedir(widget.estancia, mini: true));
      if (!widget.mini) unawaited(Capas.i.pedir(widget.estancia));
    }
    _tirarCopia();
    _mover();
  }

  @override
  void dispose() {
    widget.home.removeListener(_mover);
    Vivo.i.removeListener(_mover);
    Capas.i.removeListener(_mover);
    Reposo.i.removeListener(_mover);
    _reloj?.cancel();
    _vuelta?.dispose();
    _ticker.dispose();
    _pinta.dispose();
    _sombra?.dispose();
    _sombraTapada?.dispose();
    _copia?.dispose();
    super.dispose();
  }

  void _mover() {
    if (mounted && !_ticker.isActive) {
      _ultimo = Duration.zero;
      _parada = false;
      _ticker.start();
    }
  }

  bool _activa(String? id) => aparatoEncendido(widget.home.entities[id]);

  List<double> _objetivo(CapaLuz c, double t) {
    final s = luzNatural(widget.home);
    final e2 = c.esc * c.esc;
    List<double> por(List<double> x, double k) => [for (final v in x) v * k * e2];
    switch (c.tipo) {
      case TipoCapa.dia:
        final f = c.minimo + (1 - c.minimo) * s.dia;
        final oro = c.minimo > 0 ? 0.0 : s.oro;
        return por([c.tinte[0] * (1 + .3 * oro), c.tinte[1] * (1 - .1 * oro), c.tinte[2] * (1 - .42 * oro)], f);
      case TipoCapa.noche:
        return por(const [1, 1, 1], c.tinte[0] - c.tinte[1] * s.dia);
      case TipoCapa.cielo:
        // De día entra el sol; de noche, la misma imagen en azul y muy tenue: luz de luna.
        final d = s.dia, oro = s.oro;
        final sol = [c.tinte[0] * (1 + .3 * oro), c.tinte[1] * (1 - .1 * oro), c.tinte[2] * (1 - .42 * oro)];
        return por([for (var i = 0; i < 3; i++) (sol[i] * d + c.noche[i] * (1 - d)) * c.fuerza], 1);
      case TipoCapa.ambiente:
        final algo = widget.estancia.mandos.any((m) => _activa(m.entidad));
        return por(const [1, 1, 1], (algo ? 1.5 : 2.3) * (1 + 1.1 * s.dia));
      case TipoCapa.luz:
        final e = widget.home.entities[c.entidad];
        if (e == null) return const [0, 0, 0];
        final v = Vivo.i.nivel(e);
        final color = Vivo.tinte(Vivo.i.color(e));
        return por([for (var i = 0; i < 3; i++) color[i] / c.base[i]], v * v * c.fuerza);
      case TipoCapa.tele:
        if (!_activa(c.entidad)) return const [0, 0, 0];
        return por(const [1, 1, 1], c.fuerza * (.93 + .07 * math.sin(t / 2.1) + .04 * math.sin(t / .79)));
      case TipoCapa.aire:
        if (!_activa(c.entidad)) return const [0, 0, 0];
        return por(const [1.07, .97, .9], c.fuerza * (.94 + .04 * math.sin(t / .37) + .03 * math.sin(t / .143)));
      case TipoCapa.aparato:
        return _activa(c.entidad) ? por(const [1, 1, 1], c.fuerza) : const [0, 0, 0];
      case TipoCapa.fuego:
        if (!_activa(c.entidad)) return const [0, 0, 0];
        final f = .86 + .09 * math.sin(t / .13) + .07 * math.sin(t / .057 + 1) + .05 * math.sin(t / .031);
        return por([f, f * .9, f * .8], c.fuerza);
    }
  }

  bool get _conMovimiento {
    if (widget.mini || (MediaQuery.maybeOf(context)?.disableAnimations ?? false)) return false;
    if (widget.deriva) return true;
    if (widget.estancia.agua != null) return true;
    return widget.estancia.mandos.any((c) => c.tipo != TipoCapa.luz && c.tipo != TipoCapa.aparato && _activa(c.entidad));
  }

  void _tic(Duration ahora) {
    final dt = _ultimo == Duration.zero ? .016 : (ahora - _ultimo).inMicroseconds / 1e6;
    _ultimo = ahora;
    _t += dt;
    final imagenes = Capas.i.de(widget.estancia, widget.mini);
    if (imagenes == null) return;
    // Al abrir, la habitación nace a oscuras y sus luces se encienden solas.
    final k = _primera ? 1 - math.exp(-dt * 2.6) : 1 - math.exp(-dt * 7.0);
    var falta = 0.0;
    final cerrado = _moverTapas(dt);
    final e = widget.estancia;
    final quita = e.oscurece == 0 || _tapado == null || _tapado!.isEmpty ? 1.0 : 1 - e.oscurece * _tapado!.reduce((a, b) => a + b) / _tapado!.length;
    for (var i = 0; i < _peso.length; i++) {
      final o = i < widget.estancia.capas.length ? _objetivo(widget.estancia.capas[i], _t) : const <double>[0, 0, 0];
      for (var j = 0; j < 3; j++) {
        final d = o[j] - _peso[i][j];
        _peso[i][j] += d * k;
        falta = math.max(falta, d.abs());
      }
    }
    final aire = widget.estancia.capas.any((c) => c.tipo == TipoCapa.aire && _activa(c.entidad)) ? 1.0 : 0.0;
    _aire += (aire - _aire) * k;
    _pinta.value++;
    _ondas += ((widget.estancia.agua == null || widget.mini ? 0.0 : 1.0) - _ondas) * k;
    _quita = quita;
    final quieta = falta < .002 && (aire - _aire).abs() < .01 && cerrado;
    if (quieta) _primera = false;
    // Sin nada que mover, no se gasta batería. Con la pantalla en reposo encima, tampoco.
    if (quieta && (!_conMovimiento || (Reposo.i.activo && !widget.deriva)) &&
        (widget.mini || Capas.i.lista(widget.estancia, false))) {
      _ticker.stop();
      _parada = true;
      _tirarCopia();
      _pinta.value++;
    }
  }

  double _quita = 1;

  /// Las cortinas y las puertas no saltan: van a la velocidad de un motor. Devuelve si ya han llegado.
  bool _moverTapas(double dt) {
    final tapas = widget.estancia.tapas;
    if (tapas.isEmpty) return true;
    final meta = [for (final x in tapas) Vivo.i.cerrado(widget.home.entities[x.entidad])];
    final ahora = _tapado;
    if (ahora == null || ahora.length != meta.length || (MediaQuery.maybeOf(context)?.disableAnimations ?? false)) {
      _tapado = meta;
      return true;
    }
    var bien = true;
    for (var i = 0; i < meta.length; i++) {
      final d = meta[i] - ahora[i], paso = dt * .42;
      if (d.abs() <= paso) {
        ahora[i] = meta[i];
      } else {
        ahora[i] += d.sign * paso;
        bien = false;
      }
    }
    return bien;
  }

  @override
  Widget build(BuildContext context) {
    _densidad = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    // Los colores de las luces son los de verdad, sea cual sea el estilo de la app.
    return SinFiltroAcento(
      child: RepaintBoundary(
        child: CustomPaint(painter: _PintorEstancia(this), size: Size.infinite, isComplex: true),
      ),
    );
  }
}

class _PintorEstancia extends CustomPainter {
  _PintorEstancia(this.s)
      : estancia = s.widget.estancia,
        brillo = s.widget.brillo,
        super(repaint: s._pinta);

  final _EstanciaVivaState s;
  final Estancia estancia;
  final double brillo;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (!s._parada) {
      _dibujar(canvas, size);
      return;
    }
    final d = s._densidad, w = (size.width * d).round(), h = (size.height * d).round();
    var copia = s._copia;
    if (copia == null || copia.width != w || copia.height != h) {
      s._tirarCopia();
      final g = ui.PictureRecorder();
      final lienzo = Canvas(g)..scale(w / size.width, h / size.height);
      if (!_dibujar(lienzo, size)) {
        g.endRecording().dispose();
        return;
      }
      final foto = g.endRecording();
      copia = s._copia = foto.toImageSync(w, h);
      foto.dispose();
    }
    canvas.drawImageRect(
      copia,
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  bool _dibujar(Canvas canvas, Size size) {
    final imagenes = Capas.i.de(estancia, s.widget.mini);
    if (imagenes == null) return false;
    final n = estancia.capas.length;
    final programa = n > 4 || estancia.agua != null ? Capas.i.programaGrande : Capas.i.programa;
    if (programa == null || Capas.i.negra == null) {
      if (!Capas.i.sencillo) return false;
    } else {
      Capas.i.estrenar();
    }
    final zoom = s.widget.deriva ? 1.05 + .045 * math.sin(s._t / 19) : 1.0;
    final r = estancia.corte(size.width, size.height, zoom: zoom);
    final todo = Offset.zero & size;
    // Con las cortinas echadas entra menos luz de fuera.
    List<double> peso(int i, bool tapada) {
      final c = estancia.capas[i], p = s._peso[i];
      // A través de la tela pasa el sol, pero casi nada de la noche.
      final noche = c.tipo == TipoCapa.cielo && p[2] > 0 ? .2 + .8 * ((p[0] / p[2] - .3) / .6).clamp(0.0, 1.0) : 1.0;
      final k = tapada
          ? noche * c.escTapada * c.escTapada / math.max(1e-6, c.esc * c.esc)
          : (c.tipo == TipoCapa.dia || c.tipo == TipoCapa.noche || c.tipo == TipoCapa.cielo ? s._quita : 1.0);
      return [for (final v in p) v * k];
    }

    void capa(Rect donde, Rect corte, bool tapada) {
      final desde = tapada ? n : 0;
      final pesos = [for (var i = 0; i < n; i++) peso(i, tapada)];
      if (programa == null) {
        _sencillo(canvas, size, donde, corte, imagenes.sublist(desde, desde + n), pesos);
      } else {
        // La parte cerrada lleva su propio programa: comparte texturas, no números.
        final sh = tapada ? (s._sombraTapada ??= programa.fragmentShader()) : (s._sombra ??= programa.fragmentShader());
        _luz(sh, programa == Capas.i.programaGrande ? 10 : 4, size, corte, pesos, imagenes, desde, tapada);
        canvas.drawRect(donde, Paint()..shader = sh);
      }
    }

    capa(todo, r, false);
    final tapado = s._tapado;
    if (estancia.conTapa && tapado != null && imagenes.length >= 2 * n) {
      final z = estancia.zonaTapada!;
      Rect enPantalla(Rect x) => Rect.fromLTRB(
            (x.left - r.left) / r.width * size.width,
            (x.top - r.top) / r.height * size.height,
            (x.right - r.left) / r.width * size.width,
            (x.bottom - r.top) / r.height * size.height,
          );
      for (final (i, x) in estancia.tapas.indexed) {
        final p = tapado[i];
        if (p < .004) continue;
        // Se descubre o se tapa la ventana sin mover la imagen: lo que hay delante (una lámpara, un coche) no se mueve.
        final c = x.rect;
        final hojas = switch (x.modo) {
          'sube' => [Rect.fromLTWH(c.left, c.top, c.width, c.height * p)],
          'lado' => [Rect.fromLTWH(c.left, c.top, c.width * p, c.height)],
          _ => [Rect.fromLTWH(c.left, c.top, c.width / 2 * p, c.height), Rect.fromLTRB(c.right - c.width / 2 * p, c.top, c.right, c.bottom)],
        };
        for (final (k, hoja) in hojas.indexed) {
          final entera = enPantalla(hoja), donde = entera.intersect(todo);
          if (donde.width <= 0 || donde.height <= 0) continue;
          capa(donde, Rect.fromLTWH((r.left - z.left) / z.width, (r.top - z.top) / z.height, r.width / z.width, r.height / z.height), true);
          if (p > .985) continue;
          // El canto de la tela o de la puerta, con su sombra.
          final g = size.width * .016;
          final sombra = switch ((x.modo, k)) {
            ('sube', _) => (Rect.fromLTWH(entera.left, entera.bottom, entera.width, g), Alignment.topCenter, Alignment.bottomCenter),
            (_, 1) => (Rect.fromLTWH(entera.left - g, entera.top, g, entera.height), Alignment.centerRight, Alignment.centerLeft),
            _ => (Rect.fromLTWH(entera.right, entera.top, g, entera.height), Alignment.centerLeft, Alignment.centerRight),
          };
          canvas.drawRect(sombra.$1, Paint()..shader = LinearGradient(begin: sombra.$2, end: sombra.$3, colors: const [Color(0x8C000000), Color(0x00000000)]).createShader(sombra.$1));
        }
      }
    }
    return true;
  }

  void _luz(ui.FragmentShader sh, int hueco, Size size, Rect corte, List<List<double>> pesos, List<ui.Image> imagenes, int desde, bool tapada) {
    var i = 0;
    void f(double v) => sh.setFloat(i++, v);
    f(size.width);
    f(size.height);
    f(corte.left);
    f(corte.top);
    f(corte.width);
    f(corte.height);
    for (var n = 0; n < hueco; n++) {
      (n < pesos.length ? pesos[n] : const [0.0, 0.0, 0.0]).forEach(f);
    }
    f(estancia.calor?.dx ?? 0);
    f(estancia.calor?.dy ?? 0);
    f(s._t % 600);
    f(tapada || s.widget.mini || estancia.calor == null ? 0 : s._aire);
    f(brillo);
    f(s.widget.fundido);
    if (hueco > 4) {
      (estancia.agua ?? List.filled(11, 0.0)).forEach(f);
      f(tapada ? 0 : s._ondas);
    }
    for (var n = 0; n < hueco; n++) {
      sh.setImageSampler(n, n < pesos.length ? imagenes[desde + n] : Capas.i.negra!, filterQuality: FilterQuality.low);
    }
  }

  /// Sin motor de luz: las capas se suman tal cual, teñidas con su color.
  void _sencillo(Canvas canvas, Size size, Rect donde, Rect corte, List<ui.Image> imagenes, List<List<double>> pesos) {
    final sitio = Offset.zero & size;
    canvas.save();
    canvas.clipRect(donde);
    canvas.saveLayer(donde, Paint());
    canvas.drawRect(sitio, Paint()..color = Colors.black);
    for (var n = 0; n < imagenes.length; n++) {
      final img = imagenes[n];
      // Se conserva el tono: si una luz es muy fuerte, se recortan los tres colores a la vez.
      final p = [for (final x in pesos[n]) math.pow(math.max(0, x), .62).toDouble()];
      final tope = math.max(1.0, p.reduce(math.max));
      int c(int i) => (255 * p[i] / tope).round().clamp(0, 255);
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(corte.left * img.width, corte.top * img.height, corte.width * img.width, corte.height * img.height),
        sitio,
        Paint()
          ..filterQuality = FilterQuality.low
          ..blendMode = BlendMode.plus
          ..colorFilter = ColorFilter.mode(Color.fromARGB(255, c(0), c(1), c(2)), BlendMode.modulate),
      );
    }
    if (brillo < 1) canvas.drawRect(sitio, Paint()..color = Color.fromRGBO(0, 0, 0, 1 - brillo));
    if (s.widget.fundido < 1) {
      canvas.drawRect(
        sitio,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Colors.white, Colors.white, Color(0x00FFFFFF)],
            stops: [0, s.widget.fundido, 1],
          ).createShader(sitio),
      );
    }
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PintorEstancia old) => true;
}
