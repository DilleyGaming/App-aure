import 'package:flutter/material.dart';

import '../acento.dart';
import '../ha/ha_home.dart';
import '../i18n.dart';
import '../screens/mando_tele.dart';
import 'vivo.dart';

/// Logos de las apps de la tele (Simple Icons, CC0, y Custom Brand Icons, MIT). Se generan con `tool/logos.py`.
class LogosTele {
  LogosTele._();

  static const _f = 'AppsTele';
  static const spotify = IconData(0xE900, fontFamily: _f);
  static const netflix = IconData(0xE901, fontFamily: _f);
  static const youtube = IconData(0xE902, fontFamily: _f);
  static const youtubeMusic = IconData(0xE903, fontFamily: _f);
  static const hboMax = IconData(0xE904, fontFamily: _f);
  static const dazn = IconData(0xE905, fontFamily: _f);
  static const movistar = IconData(0xE906, fontFamily: _f);
  static const appleTv = IconData(0xE907, fontFamily: _f);
  static const twitch = IconData(0xE908, fontFamily: _f);
  static const plex = IconData(0xE909, fontFamily: _f);
  static const primeVideo = IconData(0xE90A, fontFamily: _f);
  static const disney = IconData(0xE90B, fontFamily: _f);
  static const mediaset = IconData(0xE90C, fontFamily: _f);
  static const atresplayer = IconData(0xE90D, fontFamily: _f);
  static const skyShowtime = IconData(0xE90E, fontFamily: _f);
  static const plutoTv = IconData(0xE90F, fontFamily: _f);

  /// El logo de una app por su nombre, o null si no lo tenemos.
  static IconData? de(String nombre) {
    final logo = TeleViva.deNombre(nombre).logo;
    return logo.fontFamily == _f ? logo : null;
  }
}

/// Lo que hay puesto en la tele. [propia] es falso en el menú de inicio.
class EnLaTele {
  const EnLaTele(this.nombre, {this.logo = Icons.play_circle_outline, this.color = const Color(0xFFF4EEE3), this.talla = .44, this.propia = true});

  final String nombre;

  /// Su logo; si no lo tenemos, un dibujo neutro.
  final IconData logo;
  final Color color;

  /// Tamaño del logo respecto al alto de la pantalla, para que todos pesen lo mismo a la vista.
  final double talla;

  /// Tamaño junto al nombre: los logos anchos o con letras necesitan algo más para leerse.
  double get enLinea => 20 * (talla / .46).clamp(1.0, 1.5);
  final bool propia;
}

/// La tele de la casa, siempre a través de su mando (que es quien sabe si está encendida y con qué).
/// El reproductor de Chromecast solo sabe lo que se le envía: con el TDT o Netflix cree que está apagada.
class TeleViva {
  TeleViva._();

  static const _blanco = Color(0xFFFFFFFF);
  static const _apps = <String, EnLaTele>{
    'Netflix': EnLaTele('Netflix', logo: LogosTele.netflix, color: Color(0xFFE50914), talla: .48),
    'YouTube': EnLaTele('YouTube', logo: LogosTele.youtube, color: Color(0xFFFF0000), talla: .50),
    'YouTube Kids': EnLaTele('YouTube Kids', logo: LogosTele.youtube, color: Color(0xFFFF0000), talla: .50),
    'YouTube Music': EnLaTele('YouTube Music', logo: LogosTele.youtubeMusic, color: Color(0xFFFF0000)),
    'Spotify': EnLaTele('Spotify', logo: LogosTele.spotify, color: Color(0xFF1ED760)),
    'HBO Max': EnLaTele('HBO Max', logo: LogosTele.hboMax, color: _blanco, talla: .72),
    'Movistar Plus+': EnLaTele('Movistar Plus+', logo: LogosTele.movistar, color: Color(0xFF019DF4), talla: .52),
    'Apple TV': EnLaTele('Apple TV', logo: LogosTele.appleTv, color: _blanco, talla: .62),
    'Twitch': EnLaTele('Twitch', logo: LogosTele.twitch, color: Color(0xFF9146FF)),
    'DAZN': EnLaTele('DAZN', logo: LogosTele.dazn, color: _blanco),
    'Prime Video': EnLaTele('Prime Video', logo: LogosTele.primeVideo, color: Color(0xFF1A98FF), talla: .66),
    'Disney+': EnLaTele('Disney+', logo: LogosTele.disney, color: _blanco, talla: .60),
    'Mediaset': EnLaTele('Mediaset', logo: LogosTele.mediaset, color: _blanco, talla: .56),
    'Atresplayer': EnLaTele('Atresplayer', logo: LogosTele.atresplayer, color: _blanco, talla: .72),
    'SkyShowtime': EnLaTele('SkyShowtime', logo: LogosTele.skyShowtime, color: _blanco, talla: 1),
    'Pluto TV': EnLaTele('Pluto TV', logo: LogosTele.plutoTv, color: _blanco, talla: .95),
    'Plex': EnLaTele('Plex', logo: LogosTele.plex, color: Color(0xFFEBAF00), talla: .62),
  };

  static bool encendida(HaEntity e) => Vivo.i.pendiente(e.id) ?? e.state == 'on';

  /// Qué hay puesto ahora mismo, o null si está apagada.
  static EnLaTele? puesto(HaHome home, String? id) {
    final mando = home.entities[id];
    if (mando == null || !encendida(mando)) return null;
    final crudo = (mando.attributes['current_activity'] ?? '').toString();
    var nombre = nombreAppTele(crudo);
    // Si se está enviando algo a la tele, el nombre lo sabe el Chromecast.
    final enviado = home.castDelMando(mando);
    if (nombre.isEmpty || crudo.contains('mediashell')) {
      final app = (enviado?.attributes['app_name'] ?? '').toString();
      final sirve = app.isNotEmpty && !const {'Backdrop', 'Home Assistant Cast', 'Default Media Receiver', 'Home Assistant Media'}.contains(app);
      nombre = sirve ? nombreAppTele(app) : '';
    }
    if (nombre.isEmpty || nombre == 'Inicio') return EnLaTele(t('viva.tele'), logo: Icons.tv, propia: false);
    if (nombre == 'TV') return EnLaTele(t('viva.teleDirecto'), logo: Icons.live_tv_outlined);
    return deNombre(nombre);
  }

  /// La app con ese nombre, con su logo si lo tenemos.
  static EnLaTele deNombre(String nombre) => _apps[nombre] ?? EnLaTele(nombre);

  static Future<void> poner(HaHome home, String id, bool si) async {
    Vivo.i.esperar(id, si);
    final bien = await home.service('remote', si ? 'turn_on' : 'turn_off', {'entity_id': id});
    if (!bien) Vivo.i.olvidar(id);
  }
}

/// Lo que se añade a la tele encendida de la imagen: el logo de lo que hay puesto, en blanco,
/// flotando sobre el paisaje. La luz y el paisaje los pone la propia capa de la tele.
class PantallaTele extends StatelessWidget {
  const PantallaTele({super.key, required this.puesto});

  final EnLaTele? puesto;

  @override
  Widget build(BuildContext context) {
    final p = puesto;
    return IgnorePointer(
      child: SinFiltroAcento(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 700),
          switchInCurve: Curves.easeOutCubic,
          layoutBuilder: (actual, previos) => Stack(fit: StackFit.expand, children: [...previos, if (actual != null) actual]),
          transitionBuilder: (hijo, a) => FadeTransition(opacity: a, child: hijo),
          child: p == null || !p.propia
              ? const SizedBox.expand()
              : DecoratedBox(
                  key: ValueKey(p.nombre),
                  // Una sombra muy suave detrás, para que el blanco se lea también sobre el sol.
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(radius: .9, colors: [Color(0x59000000), Color(0x2E000000), Color(0x00000000)], stops: [0, .5, 1]),
                  ),
                  child: LayoutBuilder(
                    builder: (_, c) => Center(
                      child: Icon(
                        p.logo,
                        size: c.maxHeight * p.talla,
                        color: Colors.white,
                        shadows: [Shadow(color: const Color(0x66000000), blurRadius: c.maxHeight * .10)],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
