import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../acento.dart';
import '../casa_viva/tele.dart';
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
    'com.wbd.stream': 'HBO Max',
    'com.hbo.hbonow': 'HBO Max',
    'com.spotify.tv.android': 'Spotify',
    'es.plus.yomvi': 'Movistar Plus+',
    'com.apple.atve.androidtv.appletv': 'Apple TV',
    'com.google.android.tvlauncher': 'Inicio',
    'com.google.android.apps.tv.launcherx': 'Inicio',
    'com.google.android.backdrop': 'Inicio',
    'com.google.android.apps.tv.dreamx': 'Inicio',
    'com.android.tv.settings': 'Ajustes',
    'com.google.android.apps.mediashell': '',
    'com.google.android.youtube.tvmusic': 'YouTube Music',
    'com.disney.disneyplus.tv': 'Disney+',
    'tv.accedo.mitele_xdk': 'Mediaset',
    'com.skyshowtime.skyshowtime.google': 'SkyShowtime',
    'com.filmin.androidtv': 'Filmin',
    'tv.pluto.android': 'Pluto TV',
    'com.sony.dtv.tvplayer': 'TV',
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
  // Las apps con nombre propio (configuradas en la casa) ya vienen bien escritas.
  final enlace = paquete.toLowerCase();
  for (final (clave, nombre) in const [
    ('netflix', 'Netflix'), ('youtube', 'YouTube'), ('youtu.be', 'YouTube'), ('spotify', 'Spotify'), ('primevideo', 'Prime Video'),
    ('disneyplus', 'Disney+'), ('atresplayer', 'Atresplayer'), ('rtve', 'RTVE Play'), ('twitch', 'Twitch'), ('dazn', 'DAZN'),
    ('movistar', 'Movistar Plus+'), ('yomvi', 'Movistar Plus+'), ('mitele', 'Mediaset'), ('skyshowtime', 'SkyShowtime'),
  ]) {
    if (enlace.contains(clave)) return nombre;
  }
  if (paquete.startsWith('http')) return '';
  if (!paquete.contains('.')) return paquete;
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

  /// Teclado numérico para poner un canal por número.
  Future<void> _numeros() async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (hoja) => Container(
        padding: const EdgeInsets.fromLTRB(36, 14, 36, 34),
        decoration: const BoxDecoration(
          color: AureColors.panel,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          border: Border(top: BorderSide(color: AureColors.linea)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: AureColors.linea, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 18),
            Text(t('mando.canal').toUpperCase(), style: _etiqueta(12, AureColors.dorado)),
            const SizedBox(height: 18),
            for (final fila in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
              ['GUIDE', '0', 'DPAD_CENTER'],
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final k in fila)
                      _Tecla(
                        etiqueta: k == 'GUIDE' ? t('mando.guia') : k == 'DPAD_CENTER' ? 'OK' : k,
                        texto: k == 'GUIDE' ? null : (k == 'DPAD_CENTER' ? 'OK' : k),
                        icono: k == 'GUIDE' ? Icons.view_list_outlined : null,
                        dorada: k == 'DPAD_CENTER',
                        alPulsar: () => _tecla(k, fuerte: k == 'DPAD_CENTER'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static TextStyle _etiqueta(double tam, Color color) =>
      sans(tam, color: color, weight: FontWeight.w500).copyWith(letterSpacing: tam * 0.22);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AureColors.negro,
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.35),
            radius: 1.15,
            colors: [Color(0xFF1C1B20), AureColors.negro],
          ),
        ),
        child: SafeArea(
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
              final actividad = nombreAppTele(mando.attributes['current_activity']?.toString());
              final app = actividad.isNotEmpty ? actividad : (tele?.attributes['app_name']?.toString() ?? '');
              final titulo = cast?.attributes['media_title']?.toString();
              final portada = cast?.attributes['entity_picture']?.toString();
              final sonando = (cast?.state ?? tele?.state) == 'playing';
              return LayoutBuilder(builder: (context, c) {
                final alto = c.maxHeight;
                final dial = math.min(c.maxWidth - 110, alto * 0.33).clamp(190.0, 290.0);
                final rocker = (alto * 0.19).clamp(128.0, 170.0);
                return Column(
                  children: [
                    // Cabecera
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 18, 0),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(Icons.keyboard_arrow_down, color: AureColors.gris, size: 30),
                          ),
                          const Spacer(),
                          _Encendido(encendida: encendida, alPulsar: () => _encenderApagar(mando)),
                        ],
                      ),
                    ),
                    Text(tele?.name ?? t('mando.tele'), style: serif(30), maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 6),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Row(
                        key: ValueKey('$encendida$app'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (encendida && LogosTele.de(app) != null)
                            SinFiltroAcento(child: Icon(LogosTele.de(app), size: TeleViva.deNombre(app).enLinea * .9, color: TeleViva.deNombre(app).color))
                          else
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: encendida ? AureColors.dorado : AureColors.grisOscuro,
                                boxShadow: encendida
                                    ? [BoxShadow(color: AureColors.dorado.withValues(alpha: 0.6), blurRadius: 8)]
                                    : null,
                              ),
                            ),
                          const SizedBox(width: 8),
                          Text(
                            (!encendida
                                    ? t('mando.apagada')
                                    : app.isEmpty
                                        ? t('mando.encendida')
                                        : app)
                                .toUpperCase(),
                            style: _etiqueta(11, encendida ? AureColors.doradoClaro : AureColors.gris),
                          ),
                        ],
                      ),
                    ),
                    // Lo que se está viendo, si la tele lo cuenta.
                    AnimatedSize(
                      duration: const Duration(milliseconds: 300),
                      child: titulo == null || !encendida
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.03),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: AureColors.linea),
                                ),
                                child: Row(
                                  children: [
                                    if (portada != null)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.network(
                                          portada.startsWith('http') ? portada : '${_home.baseUrl}$portada',
                                          width: 46,
                                          height: 46,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => const SizedBox(width: 46, height: 46),
                                        ),
                                      ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(titulo, style: sans(14), maxLines: 2, overflow: TextOverflow.ellipsis),
                                    ),
                                    _Fino(
                                      icono: sonando ? Icons.pause : Icons.play_arrow,
                                      etiqueta: t('mando.pausa'),
                                      tam: 42,
                                      alPulsar: () => _tecla('MEDIA_PLAY_PAUSE', fuerte: true),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                    const Spacer(flex: 3),
                    _Tactil(
                      tam: dial,
                      alMover: (direccion) => _tecla(direccion),
                      alAceptar: () => _tecla('DPAD_CENTER', fuerte: true),
                    ),
                    const Spacer(flex: 2),
                    // Atrás · Inicio · Pausa · Escribir
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 40),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _Fino(icono: Icons.arrow_back_ios_new, etiqueta: t('mando.atras'), conTexto: true, alPulsar: () => _tecla('BACK')),
                          _Fino(icono: Icons.circle_outlined, etiqueta: t('mando.inicio'), conTexto: true, alPulsar: () => _tecla('HOME')),
                          _Fino(
                            icono: Icons.play_arrow_outlined,
                            etiqueta: t('mando.pausa'),
                            conTexto: true,
                            alPulsar: () => _tecla('MEDIA_PLAY_PAUSE'),
                          ),
                          _Fino(icono: Icons.keyboard_outlined, etiqueta: t('mando.escribir'), conTexto: true, alPulsar: _escribir),
                        ],
                      ),
                    ),
                    const Spacer(flex: 2),
                    // Volumen · botones centrales · canal
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 48),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _Balancin(
                            alto: rocker,
                            texto: 'VOL',
                            arriba: Icons.add,
                            abajo: Icons.remove,
                            etiquetaArriba: t('mando.subir'),
                            etiquetaAbajo: t('mando.bajar'),
                            alEmpezar: (subir) => _empezarRepetir(subir ? 'VOLUME_UP' : 'VOLUME_DOWN'),
                            alTerminar: _pararRepetir,
                          ),
                          SizedBox(
                            height: rocker,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _Fino(icono: Icons.volume_off_outlined, etiqueta: t('mando.silencio'), tam: 42, alPulsar: () => _tecla('VOLUME_MUTE', fuerte: true)),
                                _Fino(icono: Icons.dialpad, etiqueta: t('mando.numeros'), tam: 42, alPulsar: _numeros),
                                _Fino(icono: Icons.live_tv_outlined, etiqueta: t('mando.verTele'), tam: 42, alPulsar: () => _tecla('TV', fuerte: true)),
                              ],
                            ),
                          ),
                          _Balancin(
                            alto: rocker,
                            texto: 'CH',
                            arriba: Icons.keyboard_arrow_up,
                            abajo: Icons.keyboard_arrow_down,
                            etiquetaArriba: t('mando.canalMas'),
                            etiquetaAbajo: t('mando.canalMenos'),
                            alEmpezar: (subir) => _tecla(subir ? 'CHANNEL_UP' : 'CHANNEL_DOWN', fuerte: true),
                            alTerminar: () {},
                          ),
                        ],
                      ),
                    ),
                    const Spacer(flex: 2),
                    // Apps de un toque.
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 26),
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
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 250),
                                    height: 40,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: app.startsWith(a.$1) ? AureColors.dorado : AureColors.linea,
                                        width: app.startsWith(a.$1) ? 1.2 : 1,
                                      ),
                                    ),
                                    child: Text(
                                      a.$1,
                                      style: sans(13, color: app.startsWith(a.$1) ? AureColors.dorado : AureColors.crema)
                                          .copyWith(letterSpacing: 0.6),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                  ],
                );
              });
            },
          ),
        ),
      ),
    );
  }
}

/// Botón de encendido: aro fino que brilla en dorado cuando la tele está encendida.
class _Encendido extends StatelessWidget {
  const _Encendido({required this.encendida, required this.alPulsar});

  final bool encendida;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      label: encendida ? t('mando.apagar') : t('mando.encender'),
      onTap: alPulsar,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: encendida ? AureColors.dorado : AureColors.linea, width: 1.2),
          boxShadow: encendida ? [BoxShadow(color: AureColors.dorado.withValues(alpha: 0.25), blurRadius: 18)] : null,
        ),
        child: Icon(Icons.power_settings_new, size: 20, color: encendida ? AureColors.dorado : AureColors.gris),
      ),
    );
  }
}

/// Botón fino: aro de un pelo y el icono en crema. Con [conTexto], etiqueta pequeña debajo.
class _Fino extends StatelessWidget {
  const _Fino({
    required this.icono,
    required this.etiqueta,
    required this.alPulsar,
    this.tam = 52,
    this.conTexto = false,
  });

  final IconData icono;
  final String etiqueta;
  final VoidCallback alPulsar;
  final double tam;
  final bool conTexto;

  @override
  Widget build(BuildContext context) {
    final boton = Container(
      width: tam,
      height: tam,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white.withValues(alpha: 0.06), Colors.white.withValues(alpha: 0.01)],
        ),
        border: Border.all(color: AureColors.linea),
      ),
      child: Icon(icono, color: AureColors.crema, size: tam * 0.38),
    );
    return Pressable(
      label: etiqueta,
      onTap: alPulsar,
      child: conTexto
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                boton,
                const SizedBox(height: 8),
                Text(
                  etiqueta.split(' ').first.toUpperCase(),
                  style: sans(9.5, color: AureColors.gris).copyWith(letterSpacing: 1.6),
                ),
              ],
            )
          : boton,
    );
  }
}

/// Balancín vertical (volumen o canal), como el de un mando de verdad:
/// mitad de arriba sube, mitad de abajo baja; mantener pulsado repite.
class _Balancin extends StatefulWidget {
  const _Balancin({
    required this.alto,
    required this.texto,
    required this.arriba,
    required this.abajo,
    required this.etiquetaArriba,
    required this.etiquetaAbajo,
    required this.alEmpezar,
    required this.alTerminar,
  });

  final double alto;
  final String texto;
  final IconData arriba;
  final IconData abajo;
  final String etiquetaArriba;
  final String etiquetaAbajo;
  final ValueChanged<bool> alEmpezar;
  final VoidCallback alTerminar;

  @override
  State<_Balancin> createState() => _BalancinState();
}

class _BalancinState extends State<_Balancin> {
  bool? _pulsado; // true = arriba, false = abajo

  void _fin() {
    if (_pulsado == null) return;
    setState(() => _pulsado = null);
    widget.alTerminar();
  }

  Widget _mitad(bool arriba) {
    final activa = _pulsado == arriba;
    return Expanded(
      child: Semantics(
        button: true,
        label: arriba ? widget.etiquetaArriba : widget.etiquetaAbajo,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) {
            setState(() => _pulsado = arriba);
            widget.alEmpezar(arriba);
          },
          onPointerUp: (_) => _fin(),
          onPointerCancel: (_) => _fin(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            alignment: arriba ? const Alignment(0, -0.35) : const Alignment(0, 0.35),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.vertical(
                top: arriba ? const Radius.circular(40) : Radius.zero,
                bottom: arriba ? Radius.zero : const Radius.circular(40),
              ),
              color: activa ? AureColors.dorado.withValues(alpha: 0.14) : Colors.transparent,
            ),
            child: Icon(arriba ? widget.arriba : widget.abajo, color: activa ? AureColors.dorado : AureColors.crema, size: 24),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 70,
      height: widget.alto,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(40),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.07), Colors.white.withValues(alpha: 0.015)],
        ),
        border: Border.all(color: AureColors.linea),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 8))],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Column(children: [_mitad(true), _mitad(false)]),
          IgnorePointer(
            child: Text(
              widget.texto,
              style: sans(10.5, color: AureColors.dorado, weight: FontWeight.w600).copyWith(letterSpacing: 2.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tecla del teclado numérico.
class _Tecla extends StatelessWidget {
  const _Tecla({required this.etiqueta, required this.alPulsar, this.texto, this.icono, this.dorada = false});

  final String etiqueta;
  final String? texto;
  final IconData? icono;
  final bool dorada;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      label: etiqueta,
      onTap: alPulsar,
      child: Container(
        width: 66,
        height: 66,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: dorada ? AureColors.dorado.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.03),
          border: Border.all(color: dorada ? AureColors.dorado : AureColors.linea),
        ),
        child: icono != null
            ? Icon(icono, color: AureColors.crema, size: 22)
            : Text(texto ?? '', style: serif(26, color: dorada ? AureColors.dorado : AureColors.crema)),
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
      AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  Offset _toque = Offset.zero;
  Offset _acumulado = Offset.zero;
  bool _seMovio = false;
  bool _centro = false;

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
        onTapDown: (d) => setState(() => _centro = (d.localPosition - centro).distance < tam * 0.2),
        onTapCancel: () => setState(() => _centro = false),
        onTapUp: (d) {
          final v = d.localPosition - centro;
          setState(() => _centro = false);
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
          while (_acumulado.dx.abs() >= _paso || _acumulado.dy.abs() >= _paso) {
            final dir = _direccion(_acumulado);
            widget.alMover(dir);
            _seMovio = true;
            _destello(d.localPosition);
            // Solo cuenta el eje principal: el otro se olvida para no hacer diagonales.
            _acumulado = switch (dir) {
              'DPAD_RIGHT' => Offset(_acumulado.dx - _paso, 0),
              'DPAD_LEFT' => Offset(_acumulado.dx + _paso, 0),
              'DPAD_DOWN' => Offset(0, _acumulado.dy - _paso),
              _ => Offset(0, _acumulado.dy + _paso),
            };
          }
        },
        onPanEnd: (d) {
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
                child: AnimatedScale(
                  scale: _centro ? 0.94 : 1,
                  duration: const Duration(milliseconds: 120),
                  child: Container(
                    width: tam * 0.36,
                    height: tam * 0.36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const RadialGradient(
                        center: Alignment(-0.3, -0.4),
                        radius: 1.0,
                        colors: [Color(0xFF2A2830), Color(0xFF141417)],
                      ),
                      border: Border.all(color: AureColors.dorado.withValues(alpha: 0.7), width: 1.2),
                      boxShadow: [
                        BoxShadow(color: AureColors.dorado.withValues(alpha: 0.12), blurRadius: 28),
                        const BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 6)),
                      ],
                    ),
                    child: Text('OK', style: sans(15, color: AureColors.dorado, weight: FontWeight.w600).copyWith(letterSpacing: 3)),
                  ),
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
    final rect = Rect.fromCircle(center: c, radius: r);
    // Sombra bajo el disco.
    canvas.drawCircle(
      c + const Offset(0, 10),
      r * 0.96,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.6)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
    );
    // Disco: negro mate con un leve brillo arriba a la izquierda.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.45),
          radius: 1.1,
          colors: [Color(0xFF232227), Color(0xFF111113)],
        ).createShader(rect),
    );
    // Aro exterior en degradado dorado, muy fino.
    canvas.drawCircle(
      c,
      r - 0.8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = SweepGradient(
          colors: [
            AureColors.dorado.withValues(alpha: 0.65),
            AureColors.dorado.withValues(alpha: 0.12),
            AureColors.dorado.withValues(alpha: 0.5),
            AureColors.dorado.withValues(alpha: 0.12),
            AureColors.dorado.withValues(alpha: 0.65),
          ],
        ).createShader(rect),
    );
    // Aro interior grabado.
    canvas.drawCircle(
      c,
      r * 0.62,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: 0.05),
    );
    // Cuatro puntos dorados en las direcciones.
    final punto = Paint()..color = AureColors.dorado.withValues(alpha: 0.85);
    final d = r * 0.81;
    for (final o in const [Offset(0, -1), Offset(0, 1), Offset(-1, 0), Offset(1, 0)]) {
      canvas.drawCircle(c + o * d, 2.6, punto);
    }
    // Destello donde tocas.
    if (brillo > 0 && brillo < 1) {
      canvas.save();
      canvas.clipPath(Path()..addOval(rect));
      canvas.drawCircle(
        toque,
        18 + 70 * brillo,
        Paint()
          ..shader = RadialGradient(colors: [
            AureColors.dorado.withValues(alpha: 0.28 * (1 - brillo)),
            AureColors.dorado.withValues(alpha: 0),
          ]).createShader(Rect.fromCircle(center: toque, radius: 18 + 70 * brillo)),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PintorTactil old) => old.brillo != brillo || old.toque != toque;
}
