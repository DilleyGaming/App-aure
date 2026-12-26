import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme.dart';
import '../utils.dart';

/// Reloj de reposo: hilos de oro que se mueven como una tela con poca brisa.
/// Cada minuto, una onda de luz recorre la seda y la hora cambia con ella.
class RelojSeda extends StatefulWidget {
  const RelojSeda({super.key, this.pie});

  final Widget? pie;

  @override
  State<RelojSeda> createState() => _RelojSedaState();
}

class _RelojSedaState extends State<RelojSeda> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _t = ValueNotifier<double>(0);
  Timer? _segundo;
  late DateTime _ahora = DateTime.now();
  double _onda = -10;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      final t = d.inMicroseconds / 1e6;
      // A 30 imágenes por segundo sobra: la pantalla está encendida todo el día.
      if (t - _t.value >= .031) _t.value = t;
    })..start();
    _segundo = Timer.periodic(const Duration(seconds: 1), (_) {
      final n = DateTime.now();
      if (n.minute != _ahora.minute) {
        setState(() => _ahora = n);
        _onda = _t.value;
      }
    });
  }

  @override
  void dispose() {
    _segundo?.cancel();
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return LayoutBuilder(builder: (context, c) {
      final cuerpo = math.min(c.maxHeight * .38, c.maxWidth * (c.maxWidth < c.maxHeight ? .31 : .245));
      final texto = hora(_ahora);
      // Las pantallas de pared están fijas: unos píxeles de paseo evitan marcas.
      final paso = _ahora.minute % 8;
      final dx = const [0.0, 3, 5, 3, 0, -3, -5, -3][paso], dy = const [-4.0, -3, 0, 3, 4, 3, 0, -3][paso];
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _Hilos(_t, quieto, () => _onda))),
          AnimatedSlide(
            duration: const Duration(seconds: 6),
            offset: Offset(dx / math.max(1, c.maxWidth), dy / math.max(1, c.maxHeight)),
            child: Center(
              child: Semantics(
                label: texto,
                child: ExcludeSemantics(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < texto.length; i++)
                          SizedBox(
                            width: cuerpo * (texto[i] == ':' ? .30 : .575),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 1500),
                              switchInCurve: const Interval(.35, 1, curve: Curves.easeOutCubic),
                              switchOutCurve: const Interval(.45, 1, curve: Curves.easeIn),
                              transitionBuilder: (hijo, a) => FadeTransition(
                                opacity: a,
                                child: SlideTransition(
                                  position: Tween(begin: const Offset(0, .10), end: Offset.zero).animate(a),
                                  child: hijo,
                                ),
                              ),
                              child: Text(
                                texto[i],
                                key: ValueKey('$i${texto[i]}'),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.visible,
                                style: TextStyle(
                                  fontFamily: 'Jost',
                                  fontSize: cuerpo,
                                  height: 1,
                                  color: AureColors.crema,
                                  fontWeight: FontWeight.w200,
                                  fontVariations: const [FontVariation('wght', 200)],
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                  shadows: [
                                    Shadow(color: const Color(0xFF09080A), blurRadius: cuerpo * .16),
                                    Shadow(color: const Color(0xFF09080A), blurRadius: cuerpo * .08),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.pie != null) Align(alignment: Alignment.bottomCenter, child: widget.pie),
        ],
      );
    });
  }
}

class _Hilos extends CustomPainter {
  _Hilos(this.reloj, this.quieto, this.onda) : super(repaint: reloj);

  final ValueNotifier<double> reloj;
  final bool quieto;
  final double Function() onda;

  static const _hilos = 46;
  static const _tramos = 72;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, alto = size.height;
    // En vertical, las ondas se calman para que siga pareciendo una tela.
    final h = math.min(alto, w * .95), centroY = alto / 2;
    final t = quieto ? 40.0 : reloj.value + 40;
    final respira = .72 + .28 * math.sin(t * 6.283 / 7);
    // Un reflejo lento recorre la tela y, al cambiar el minuto, pasa una onda más viva.
    final desde = quieto ? 99.0 : reloj.value - onda();
    final pulso = desde < 5 ? math.sin(desde / 5 * math.pi) : 0.0;
    final brillo = pulso > 0 ? desde / 5 * 1.3 - .15 : (t / 16) % 1.5 - .25;
    final pincel = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, alto / 620);
    for (var i = 0; i < _hilos; i++) {
      final f = i / (_hilos - 1), a = math.sin(f * math.pi), y0 = centroY + h * (f - .5) * .34;
      final camino = Path();
      for (var k = 0; k <= _tramos; k++) {
        final u = k / _tramos, e = math.pow(math.sin(u * math.pi), .6).toDouble();
        final y = y0 +
            h * e * (.17 * math.sin(u * 5.1 + t * .26 + f * 1.5) +
                .085 * math.sin(u * 9.3 - t * .19 + f * 3.6) +
                .04 * math.sin(u * 15 + t * .31 - f * 5) +
                .03 * pulso * math.sin(u * 22 - t * 3.2 + f * 2));
        final x = (u * 1.16 - .08) * w;
        k == 0 ? camino.moveTo(x, y) : camino.lineTo(x, y);
      }
      final alfa = .1 + .5 * a * respira;
      final base = Color.fromRGBO((196 + 50 * a).round(), (146 + 66 * a).round(), (80 + 80 * a).round(), 1);
      final claro = Color.lerp(base, const Color(0xFFFFF3D6), .7)!;
      final centro = (brillo + (f - .5) * .12).clamp(.0, 1.0).toDouble();
      final viva = brillo > -.12 && brillo < 1.12 ? (.22 + .4 * pulso) * a : 0.0;
      pincel.shader = LinearGradient(
        colors: [
          base.withValues(alpha: alfa),
          claro.withValues(alpha: (alfa + viva).clamp(0.0, 1.0)),
          base.withValues(alpha: alfa),
        ],
        stops: [(centro - .16).clamp(0.0, 1.0), centro, (centro + .16).clamp(0.0, 1.0)],
      ).createShader(Offset.zero & size);
      canvas.drawPath(camino, pincel);
    }
  }

  @override
  bool shouldRepaint(_Hilos old) => true;
}
