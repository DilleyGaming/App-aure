import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ha/ha_home.dart';
import '../i18n.dart';
import '../perfil.dart';
import '../rutinas.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Mando de la tele: negro y dorado, con lo justo. Cada pulsación sale al momento por la
/// conexión abierta con la casa (sin esperar respuesta) y vibra un poco.
Future<void> abrirMandoTele(BuildContext context, HaHome home) {
  return Navigator.of(context).push(PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, __, ___) => MandoTele(home: home),
    transitionsBuilder: (_, a, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.04), end: Offset.zero)
            .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  ));
}

/// Nombre bonito de la app que hay abierta en la tele.
String nombreAppTele(String? paquete) {
  if (paquete == null || paquete.isEmpty) return '';
  const conocidas = {
    'com.netflix.ninja': 'Netflix',
    'com.google.android.youtube.tv': 'YouTube',
    'com.google.android.youtube.tvkids': 'YouTube Kids',
    'com.amazon.amazonvideo.livingroom': 'Prime Video',
    'com.disney.disneyplus': 'Disney+',
    'com.wbd.stream': 'Max',
    'com.hbo.hbonow': 'Max',
    'com.spotify.tv.android': 'Spotify',
    'es.plus.yomvi': 'Movistar Plus+',
    'com.apple.atve.androidtv.appletv': 'Apple TV',
    'com.google.android.tvlauncher': 'Inicio',
    'com.google.android.apps.tv.launcherx': 'Inicio',
    'com.sony.dtv.tvx': 'TV',
    'com.plexapp.android': 'Plex',
    'com.twitch.android.app': 'Twitch',
    'tv.twitch.android.app': 'Twitch',
    'com.dazn': 'DAZN',
    'com.rtve.androidtv': 'RTVE Play',
    'com.atresmedia.atresplayer': 'Atresplayer',
    'es.mediaset.mitelenovo': 'Mediaset',
    'com.skyshowtime.skyshowtime': 'SkyShowtime',
  };
  if (conocidas.containsKey(paquete)) return conocidas[paquete]!;
  if (paquete.startsWith('http')) return '';
  final ultimo = paquete.split('.').last;
  return ultimo.isEmpty ? paquete : ultimo[0].toUpperCase() + ultimo.substring(1);
}

class MandoTele extends StatefulWidget {
  const MandoTele({super.key, required this.home});

  final HaHome home;

  @override
  State<MandoTele> createState() => _MandoTeleState();
}

class _MandoTeleState extends State<MandoTele> {
  Timer? _repetir;

  HaHome get _home => widget.home;

  @override
  void dispose() {
    _repetir?.cancel();
    super.dispose();
  }

  void _tecla(String comando, {bool fuerte = false}) {
    final mando = _home.mandoTele;
    if (mando == null) return;
    fuerte ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick();
    _home.ya('remote', 'send_command', {'entity_id': mando.id, 'command': comando});
  }

  /// Mantener pulsado repite (volumen).
  void _empezarRepetir(String comando) {
    _tecla(comando);
    _repetir?.cancel();
    _repetir = Timer.periodic(const Duration(milliseconds: 160), (_) => _tecla(comando));
  }

  void _pararRepetir() {
    _repetir?.cancel();
    _repetir = null;
  }

  void _encenderApagar(HaEntity mando) {
    HapticFeedback.heavyImpact();
    _home.ya('remote', mando.state == 'on' ? 'turn_off' : 'turn_on', {'entity_id': mando.id});
  }

  Future<void> _abrirApp(String nombre, String enlace) async {
    final mando = _home.mandoTele;
    if (mando == null) return;
    HapticFeedback.mediumImpact();
    // Netflix con tu perfil: lo hace la casa (sabe quién eres y entra en tu perfil).
    if (nombre == 'Netflix' && PerfilStore.i.perfilNetflix > 0) {
      unawaited(hablarConAure(_home, 'pon netflix'));
      return;
    }
    _home.ya('remote', 'turn_on', {'entity_id': mando.id, 'activity': enlace});
  }

  Future<void> _escribir() async {
    final controlador = TextEditingController();
    final texto = await showDialog<String>(
      context: context,
      barrierColor: Colors.black54,
      builder: (dialogo) => AlertDialog(
        backgroundColor: AureColors.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(t('mando.escribir'), style: serif(22)),
        content: TextField(
          controller: controlador,
          autofocus: true,
          style: sans(17),
          textInputAction: TextInputAction.send,
          onSubmitted: (v) => Navigator.of(dialogo).pop(v),
          decoration: InputDecoration(
            hintText: t('mando.escribirHint'),
            hintStyle: sans(16, color: AureColors.grisOscuro),
            enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: AureColors.linea)),
            focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: AureColors.dorado)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogo).pop(),
            child: Text(t('comun.cancelar'), style: sans(15, color: AureColors.gris)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogo).pop(controlador.text),
            child: Text(t('mando.enviar'), style: sans(15, color: AureColors.dorado)),
          ),
        ],
      ),
    );
    controlador.dispose();
    if (texto == null || texto.trim().isEmpty) return;
    _tecla('text:${texto.trim()}', fuerte: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AureColors.negro,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _home,
          builder: (context, _) {
            final mando = _home.mandoTele;
            if (mando == null) {
              return Center(child: Text(t('mando.sinTele'), style: sans(16, color: AureColors.gris)));
            }
            final tele = _home.teleDelMando(mando);
            final cast = _home.castDelMando(mando);
            final encendida = mando.state == 'on';
            final app = nombreAppTele(mando.attributes['current_activity']?.toString()).isNotEmpty
                ? nombreAppTele(mando.attributes['current_activity']?.toString())
                : (tele?.attributes['app_name']?.toString() ?? '');
            final titulo = cast?.attributes['media_title']?.toString();
            final portada = cast?.attributes['entity_picture']?.toString();
            final sonando = (cast?.state ?? tele?.state) == 'playing';
            return LayoutBuilder(builder: (context, c) {
              final circulo = math.min(c.maxWidth - 72, c.maxHeight * 0.40).clamp(200.0, 320.0);
              return Column(
                children: [
                  // Cabecera: volver, nombre y encender/apagar.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 16, 0),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.keyboard_arrow_down, color: AureColors.gris, size: 30),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tele?.name ?? t('mando.tele'), style: serif(24), maxLines: 1, overflow: TextOverflow.ellipsis),
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 300),
                                child: Text(
                                  !encendida
                                      ? t('mando.apagada')
                                      : app.isEmpty
                                          ? t('mando.encendida')
                                          : t('mando.ahora', {'app': app}),
                                  key: ValueKey('$encendida$app'),
                                  style: sans(13, color: encendida ? AureColors.doradoClaro : AureColors.gris),
                                ),
                              ),
                            ],
                          ),
                        ),
                        _Redondo(
                          icono: Icons.power_settings_new,
                          etiqueta: encendida ? t('mando.apagar') : t('mando.encender'),
                          activo: encendida,
                          tam: 52,
                          alPulsar: () => _encenderApagar(mando),
                        ),
                      ],
                    ),
                  ),
                  // Lo que se está viendo (si la tele lo cuenta).
                  AnimatedSize(
                    duration: const Duration(milliseconds: 300),
                    child: titulo == null || !encendida
                        ? const SizedBox(width: double.infinity, height: 8)
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: aureCard(radius: 18),
                              child: Row(
                                children: [
                                  if (portada != null)
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.network(
                                        portada.startsWith('http') ? portada : '${_home.baseUrl}$portada',
                                        width: 52,
                                        height: 52,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => const SizedBox(width: 52, height: 52),
                                      ),
                                    ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(titulo, style: sans(15), maxLines: 2, overflow: TextOverflow.ellipsis),
                                  ),
                                  _Redondo(
                                    icono: sonando ? Icons.pause : Icons.play_arrow,
                                    etiqueta: t('mando.pausa'),
                                    tam: 44,
                                    alPulsar: () => _tecla('MEDIA_PLAY_PAUSE', fuerte: true),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  const Spacer(),
                  // El círculo: deslizar para moverse, tocar para aceptar.
                  _Tactil(
                    tam: circulo,
                    alMover: (direccion) => _tecla(direccion),
                    alAceptar: () => _tecla('DPAD_CENTER', fuerte: true),
                  ),
                  const SizedBox(height: 28),
                  // Atrás · Inicio · Pausa · Escribir
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 36),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _Redondo(icono: Icons.arrow_back, etiqueta: t('mando.atras'), alPulsar: () => _tecla('BACK')),
                        _Redondo(icono: Icons.home_outlined, etiqueta: t('mando.inicio'), alPulsar: () => _tecla('HOME')),
                        _Redondo(
                          icono: Icons.play_arrow_outlined,
                          icono2: Icons.pause,
                          etiqueta: t('mando.pausa'),
                          alPulsar: () => _tecla('MEDIA_PLAY_PAUSE'),
                        ),
                        _Redondo(icono: Icons.keyboard_outlined, etiqueta: t('mando.escribir'), alPulsar: _escribir),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  // Volumen: mantener pulsado para subir o bajar seguido.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 36),
                    child: Container(
                      height: 64,
                      decoration: BoxDecoration(
                        color: AureColors.panel,
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(color: AureColors.linea),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _BotonVolumen(
                              icono: Icons.remove,
                              etiqueta: t('mando.bajar'),
                              alEmpezar: () => _empezarRepetir('VOLUME_DOWN'),
                              alTerminar: _pararRepetir,
                            ),
                          ),
                          Container(width: 1, height: 28, color: AureColors.linea),
                          Semantics(
                            button: true,
                            label: t('mando.silencio'),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _tecla('VOLUME_MUTE', fuerte: true),
                              child: SizedBox(
                                width: 80,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(Icons.volume_off_outlined, color: AureColors.gris, size: 20),
                                    const SizedBox(height: 2),
                                    Text(t('mando.volumen'), style: sans(11, color: AureColors.grisOscuro)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Container(width: 1, height: 28, color: AureColors.linea),
                          Expanded(
                            child: _BotonVolumen(
                              icono: Icons.add,
                              etiqueta: t('mando.subir'),
                              alEmpezar: () => _empezarRepetir('VOLUME_UP'),
                              alTerminar: _pararRepetir,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  // Apps de un toque.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      children: [
                        for (final a in const [
                          ('Netflix', 'https://www.netflix.com/title'),
                          ('YouTube', 'https://www.youtube.com'),
                          ('Prime', 'https://app.primevideo.com'),
                          ('Disney+', 'https://www.disneyplus.com'),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Pressable(
                                label: a.$1,
                                onTap: () => _abrirApp(a.$1, a.$2),
                                child: Container(
                                  height: 46,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(23),
                                    border: Border.all(
                                      color: app.startsWith(a.$1) ? AureColors.dorado : AureColors.linea,
                                    ),
                                    color: app.startsWith(a.$1) ? AureColors.dorado.withValues(alpha: 0.12) : null,
                                  ),
                                  child: Text(a.$1, style: sans(14, weight: FontWeight.w500)),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 26),
                ],
              );
            });
          },
        ),
      ),
    );
  }
}

/// Botón redondo del mando.
class _Redondo extends StatelessWidget {
  const _Redondo({
    required this.icono,
    required this.etiqueta,
    required this.alPulsar,
    this.icono2,
    this.activo = false,
    this.tam = 60,
  });

  final IconData icono;
  final IconData? icono2;
  final String etiqueta;
  final VoidCallback alPulsar;
  final bool activo;
  final double tam;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      label: etiqueta,
      onTap: alPulsar,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: tam,
        height: tam,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: activo ? AureColors.dorado.withValues(alpha: 0.16) : AureColors.panel,
          border: Border.all(color: activo ? AureColors.dorado : AureColors.linea),
        ),
        child: icono2 == null
            ? Icon(icono, color: activo ? AureColors.dorado : AureColors.crema, size: tam * 0.4)
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icono, color: AureColors.crema, size: tam * 0.3),
                  Icon(icono2, color: AureColors.crema, size: tam * 0.26),
                ],
              ),
      ),
    );
  }
}

/// Mitad del botón de volumen: al tocar sube/baja una vez; manteniendo, sigue.
class _BotonVolumen extends StatefulWidget {
  const _BotonVolumen({required this.icono, required this.etiqueta, required this.alEmpezar, required this.alTerminar});

  final IconData icono;
  final String etiqueta;
  final VoidCallback alEmpezar;
  final VoidCallback alTerminar;

  @override
  State<_BotonVolumen> createState() => _BotonVolumenState();
}

class _BotonVolumenState extends State<_BotonVolumen> {
  bool _pulsado = false;

  void _fin() {
    if (!_pulsado) return;
    setState(() => _pulsado = false);
    widget.alTerminar();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.etiqueta,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          setState(() => _pulsado = true);
          widget.alEmpezar();
        },
        onPointerUp: (_) => _fin(),
        onPointerCancel: (_) => _fin(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            color: _pulsado ? AureColors.dorado.withValues(alpha: 0.16) : Colors.transparent,
          ),
          child: Icon(widget.icono, color: _pulsado ? AureColors.dorado : AureColors.crema, size: 28),
        ),
      ),
    );
  }
}

/// El círculo táctil: tocar el centro acepta; tocar un borde o deslizar mueve.
/// Deslizar y mantener el dedo va pasando de una en una, como en el mando de verdad.
class _Tactil extends StatefulWidget {
  const _Tactil({required this.tam, required this.alMover, required this.alAceptar});

  final double tam;
  final ValueChanged<String> alMover;
  final VoidCallback alAceptar;

  @override
  State<_Tactil> createState() => _TactilState();
}

class _TactilState extends State<_Tactil> with SingleTickerProviderStateMixin {
  late final AnimationController _brillo =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  Offset _toque = Offset.zero;
  Offset _acumulado = Offset.zero;
  bool _seMovio = false;

  static const _paso = 34.0;

  @override
  void dispose() {
    _brillo.dispose();
    super.dispose();
  }

  void _destello(Offset donde) {
    _toque = donde;
    _brillo.forward(from: 0);
  }

  String _direccion(Offset d) {
    if (d.dx.abs() > d.dy.abs()) return d.dx > 0 ? 'DPAD_RIGHT' : 'DPAD_LEFT';
    return d.dy > 0 ? 'DPAD_DOWN' : 'DPAD_UP';
  }

  @override
  Widget build(BuildContext context) {
    final tam = widget.tam;
    final centro = Offset(tam / 2, tam / 2);
    return Semantics(
      label: t('mando.tactil'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final v = d.localPosition - centro;
          _destello(d.localPosition);
          if (v.distance < tam * 0.2) {
            widget.alAceptar();
          } else {
            widget.alMover(_direccion(v));
          }
        },
        onPanStart: (d) {
          _acumulado = Offset.zero;
          _seMovio = false;
        },
        onPanUpdate: (d) {
          _acumulado += d.delta;
          // Cada trozo de recorrido es una pulsación de flecha.
          while (_acumulado.dx.abs() >= _paso || _acumulado.dy.abs() >= _paso) {
            final dir = _direccion(_acumulado);
            widget.alMover(dir);
            _seMovio = true;
            _destello(d.localPosition);
            _acumulado = switch (dir) {
              'DPAD_RIGHT' => _acumulado - const Offset(_paso, 0),
              'DPAD_LEFT' => _acumulado + const Offset(_paso, 0),
              'DPAD_DOWN' => _acumulado - const Offset(0, _paso),
              _ => _acumulado + const Offset(0, _paso),
            };
            // Solo cuenta el eje principal: el otro se olvida para no hacer diagonales.
            _acumulado = dir == 'DPAD_LEFT' || dir == 'DPAD_RIGHT' ? Offset(_acumulado.dx, 0) : Offset(0, _acumulado.dy);
          }
        },
        onPanEnd: (d) {
          // Un deslizamiento corto y rápido también cuenta como una flecha.
          if (!_seMovio && d.velocity.pixelsPerSecond.distance > 250) {
            widget.alMover(_direccion(d.velocity.pixelsPerSecond));
          }
        },
        child: SizedBox(
          width: tam,
          height: tam,
          child: AnimatedBuilder(
            animation: _brillo,
            builder: (context, _) => CustomPaint(
              painter: _PintorTactil(toque: _toque, brillo: _brillo.value),
              child: Center(
                child: Container(
                  width: tam * 0.36,
                  height: tam * 0.36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AureColors.panelAlto,
                    border: Border.all(color: AureColors.dorado.withValues(alpha: 0.55)),
                    boxShadow: [
                      BoxShadow(color: AureColors.dorado.withValues(alpha: 0.10), blurRadius: 24),
                    ],
                  ),
                  child: Text('OK', style: sans(17, color: AureColors.dorado, weight: FontWeight.w600)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PintorTactil extends CustomPainter {
  _PintorTactil({required this.toque, required this.brillo});

  final Offset toque;
  final double brillo;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    // Fondo: disco oscuro con un aro dorado muy fino.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [AureColors.panel, AureColors.negro]).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = AureColors.dorado.withValues(alpha: 0.35),
    );
    // Flechas finas en los cuatro lados.
    final flecha = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = AureColors.gris;
    final d = r * 0.78;
    const a = 8.0;
    for (final (dx, dy) in const [(0.0, -1.0), (0.0, 1.0), (-1.0, 0.0), (1.0, 0.0)]) {
      final p = c + Offset(dx * d, dy * d);
      final perp = Offset(-dy, dx);
      final atras = Offset(-dx, -dy) * a;
      final path = Path()
        ..moveTo((p + atras + perp * a).dx, (p + atras + perp * a).dy)
        ..lineTo(p.dx, p.dy)
        ..lineTo((p + atras - perp * a).dx, (p + atras - perp * a).dy);
      canvas.drawPath(path, flecha);
    }
    // Destello dorado donde tocas.
    if (brillo > 0 && brillo < 1) {
      canvas.save();
      canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
      canvas.drawCircle(
        toque,
        20 + 60 * brillo,
        Paint()..color = AureColors.dorado.withValues(alpha: 0.22 * (1 - brillo)),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PintorTactil old) => old.brillo != brillo || old.toque != toque;
}
