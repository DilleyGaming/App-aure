import 'dart:async';

import 'package:flutter/material.dart';

import '../acento.dart';
import '../ha/ha_home.dart';
import '../i18n.dart';
import '../pin.dart';
import '../screens/casa_extra.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/avisos.dart';
import '../widgets/color_luz.dart';
import '../widgets/common.dart';
import '../widgets/hoja.dart';
import 'mandos.dart';
import 'vivo.dart';

/// Focos que lleva dentro un grupo de luces (los grupos de Home Assistant los dicen en `entity_id`).
List<HaEntity> focosDe(HaHome home, HaEntity luz) => [
      for (final id in (luz.attributes['entity_id'] as List? ?? const []))
        if (home.entities[id.toString()] != null) home.entities[id.toString()]!,
    ];

/// Puertas, portones y cerraduras: abrirlas siempre se confirma, aunque se toquen sin querer.
bool esAcceso(HaEntity e) =>
    e.domain == 'lock' ||
    (e.domain == 'cover' && const {'garage', 'gate', 'door'}.contains(e.attributes['device_class']));

Future<bool> confirmarApertura(BuildContext context, HaEntity e) async {
  final si = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: AureColors.panelAlto,
      title: Text(t('villa.abrirPregunta', {'n': e.name}), style: serif(23)),
      content: Text(t('villa.abrirAviso'), style: sans(15, color: AureColors.gris)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('comun.cancelar'), style: sans(15, color: AureColors.gris))),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text(t('villa.abrir'), style: sans(15, weight: FontWeight.w700, color: AureColors.dorado))),
      ],
    ),
  );
  if (si != true || !context.mounted) return false;
  // En la tablet de la pared, si hay PIN, también se pide.
  return PinPared.comprobar(context);
}

/// Abre o cierra una cortina, una puerta o una cerradura.
Future<void> alternarApertura(BuildContext context, HaHome home, HaEntity e) async {
  if (e.domain == 'lock') {
    final cerrada = e.state == 'locked';
    if (cerrada && !await confirmarApertura(context, e)) return;
    Tacto.confirmar();
    await home.service('lock', cerrada ? 'unlock' : 'lock', {'entity_id': e.id});
    return;
  }
  final abrir = Vivo.i.abierta(e) < .5;
  if (abrir && esAcceso(e) && !await confirmarApertura(context, e)) return;
  Tacto.encender();
  Vivo.i.mover(home, e, abrir ? 1 : 0);
}

/// Barra ancha que se arrastra: luces de toda la estancia, cortinas y puertas.
class BarraAncha extends StatelessWidget {
  const BarraAncha({super.key, required this.etiqueta, required this.valor, required this.texto, required this.color, required this.alTocar, this.alMover, this.icono});

  final String etiqueta;
  final double valor;
  final String texto;
  final Color color;
  final IconData? icono;
  final VoidCallback alTocar;
  final void Function(double v, bool fin)? alMover;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    const sombra = [Shadow(color: Color(0xCC000000), blurRadius: 5, offset: Offset(0, 1))];
    return Semantics(
      slider: alMover != null,
      button: alMover == null,
      label: etiqueta,
      value: alMover == null ? texto : '${(valor * 100).round()} %',
      increasedValue: alMover == null ? null : '${((valor + .1).clamp(0.0, 1.0) * 100).round()} %',
      decreasedValue: alMover == null ? null : '${((valor - .1).clamp(0.0, 1.0) * 100).round()} %',
      onIncrease: alMover == null ? null : () => alMover!((valor + .1).clamp(0.0, 1.0), true),
      onDecrease: alMover == null ? null : () => alMover!((valor - .1).clamp(0.0, 1.0), true),
      onTap: alTocar,
      child: LayoutBuilder(builder: (context, c) {
        double de(double x) => (rtl ? 1 - x / c.maxWidth : x / c.maxWidth).clamp(0.0, 1.0).toDouble();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: alTocar,
          onHorizontalDragUpdate: alMover == null ? null : (d) => alMover!(de(d.localPosition.dx), false),
          onHorizontalDragEnd: alMover == null
              ? null
              : (_) {
                  Tacto.toque();
                  alMover!(valor, true);
                },
          child: Container(
            height: 58,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: AureColors.panelAlto, borderRadius: BorderRadius.circular(19)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                SinFiltroAcento(
                  child: AnimatedFractionallySizedBox(
                    duration: const Duration(milliseconds: 90),
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: valor.clamp(0.0, 1.0).toDouble(),
                    child: ColoredBox(color: Color.lerp(const Color(0xFF17161A), color, .55)!),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      if (icono != null) ...[Icon(icono, size: 20, color: AureColors.crema, shadows: sombra), const SizedBox(width: 12)],
                      Expanded(
                        child: Text(etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(16, weight: FontWeight.w700).copyWith(shadows: sombra)),
                      ),
                      Text(texto, style: sans(15, weight: FontWeight.w600).copyWith(shadows: sombra)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// Las luces de una estancia grande, de dos en dos. Tocar enciende, arrastrar regula y mantener abre su ficha.
class RejillaLuces extends StatelessWidget {
  const RejillaLuces({super.key, required this.home, required this.luces});

  final HaHome home;
  final List<HaEntity> luces;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final ancho = (c.maxWidth - 10) / 2;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (i, l) in luces.indexed)
            SizedBox(
              width: luces.length.isOdd && i == luces.length - 1 ? c.maxWidth : ancho,
              child: _LuzCompacta(key: ValueKey(l.id), home: home, luz: l),
            ),
        ],
      );
    });
  }
}

class _LuzCompacta extends StatelessWidget {
  const _LuzCompacta({super.key, required this.home, required this.luz});

  final HaHome home;
  final HaEntity luz;

  @override
  Widget build(BuildContext context) {
    final v = Vivo.i.nivel(luz), si = v > .01;
    final sinSenal = luz.state == 'unavailable';
    final color = Vivo.i.color(luz);
    final focos = focosDe(home, luz).length;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    void ficha() {
      Tacto.confirmar();
      abrirFichaLuz(context, home, luz.id);
    }

    return Semantics(
      button: true,
      toggled: si,
      label: luz.name,
      value: '${(v * 100).round()} %',
      onTap: () => tocarAparato(context, home, luz.id),
      onLongPress: ficha,
      child: LayoutBuilder(builder: (context, c) {
        double de(double x) => (rtl ? 1 - x / c.maxWidth : x / c.maxWidth).clamp(0.0, 1.0).toDouble();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => tocarAparato(context, home, luz.id),
          onLongPress: ficha,
          onHorizontalDragUpdate: sinSenal ? null : (d) => Vivo.i.brillo(home, luz, de(d.localPosition.dx), fin: false),
          onHorizontalDragEnd: sinSenal
              ? null
              : (_) {
                  Tacto.toque();
                  Vivo.i.brillo(home, luz, Vivo.i.nivel(luz));
                },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            height: 66,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: si ? const Color(0xFF26242A) : AureColors.panelAlto, borderRadius: BorderRadius.circular(18)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                SinFiltroAcento(
                  child: AnimatedFractionallySizedBox(
                    duration: const Duration(milliseconds: 90),
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: v.clamp(0.0, 1.0).toDouble(),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      color: Color.lerp(const Color(0xFF17161A), color, .5),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 4, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(luz.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _sombra(sans(15, weight: FontWeight.w700))),
                            const SizedBox(height: 2),
                            Text(
                              sinSenal
                                  ? t('viva.sinSenalCorto')
                                  : [
                                      si ? '${(v * 100).round()} %' : t('viva.apagada'),
                                      if (focos > 1) t('villa.focos', {'n': '$focos'}),
                                    ].join('  ·  '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _sombra(sans(13, color: si ? const Color(0xFFF1E8DA) : AureColors.gris)),
                            ),
                          ],
                        ),
                      ),
                      // El color de esta luz sola: se ve y se toca.
                      Pressable(
                        label: '${t('luz.colorBoton')}, ${luz.name}',
                        onTap: ficha,
                        child: SizedBox(
                          width: 40,
                          height: 66,
                          child: Center(
                            child: SinFiltroAcento(
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: si ? color : const Color(0x22FFFFFF),
                                  border: Border.all(color: si ? Colors.white : const Color(0x55FFFFFF), width: 1.6),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  static TextStyle _sombra(TextStyle s) => s.copyWith(shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 5, offset: Offset(0, 1))]);
}

/// Una luz (o un grupo) a fondo: intensidad, color y cada foco por separado.
void abrirFichaLuz(BuildContext context, HaHome home, String id) {
  abrirHoja<void>(context, builder: (hoja) {
    return ListenableBuilder(
      listenable: Listenable.merge([home, Vivo.i]),
      builder: (context, _) {
        final luz = home.entities[id];
        if (luz == null) return const SizedBox.shrink();
        final focos = focosDe(home, luz);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AsaHoja(),
              const SizedBox(height: 6),
              Text(luz.name, textAlign: TextAlign.center, style: serif(27)),
              Text(home.areaName(home.areaOf(id)) ?? '', textAlign: TextAlign.center, style: sans(14, color: AureColors.gris)),
              const SizedBox(height: 18),
              BarraLuz(home: home, luz: luz),
              if (luzConColor(luz)) ...[const SizedBox(height: 10), ColoresLuz(home: home, luces: [luz])],
              if (focos.length > 1) ...[
                const SizedBox(height: 18),
                Text(t('villa.unoAUno'), textAlign: TextAlign.center, style: sans(14, color: AureColors.dorado)),
                const SizedBox(height: 10),
                RejillaLuces(home: home, luces: focos),
              ],
            ],
          ),
        );
      },
    );
  });
}

/// «Cortinas cerradas», «Portón abierto»: en español concuerda con el nombre del aparato.
String _concuerda(HaEntity e, String clave) {
  final n = e.name.trim().toLowerCase();
  final varon = RegExp(r'^(port[oó]n|toldo|estor|techo|garaje)').hasMatch(n), varios = n.split(' ').first.endsWith('s');
  return t(varon ? (varios ? '${clave}MP' : '${clave}M') : (varios ? '${clave}P' : clave));
}

/// Cortina, persiana, toldo, cubierta, puerta de garaje o portón.
class BarraApertura extends StatelessWidget {
  const BarraApertura({super.key, required this.home, required this.id});

  final HaHome home;
  final String id;

  @override
  Widget build(BuildContext context) {
    final e = home.entities[id];
    if (e == null) return const SizedBox.shrink();
    final v = Vivo.i.abierta(e), acceso = esAcceso(e);
    final texto = e.state == 'unavailable'
        ? t('viva.sinSenalCorto')
        : v < .02
            ? _concuerda(e, 'villa.cerrada')
            : v > .98
                ? _concuerda(e, 'villa.abierta')
                : '${(v * 100).round()} %';
    return BarraAncha(
      etiqueta: e.name,
      valor: v,
      texto: texto,
      icono: switch (e.attributes['device_class']) {
        'garage' => Icons.garage_outlined,
        'gate' => Icons.fence_outlined,
        'awning' => Icons.deck_outlined,
        _ => v < .5 ? Icons.curtains_closed_outlined : Icons.curtains_outlined,
      },
      color: acceso ? const Color(0xFFE0A04A) : const Color(0xFFCDBFA6),
      alTocar: () => unawaited(alternarApertura(context, home, e)),
      // Una puerta no se abre arrastrando el dedo: solo tocando y confirmando.
      alMover: acceso || !Vivo.conPosicion(e) ? null : (v, fin) => Vivo.i.mover(home, e, v, fin: fin),
    );
  }
}

/// Temperatura de una zona: la que hay y la que quieres.
class TarjetaClima extends StatelessWidget {
  const TarjetaClima({super.key, required this.home, required this.id});

  final HaHome home;
  final String id;

  @override
  Widget build(BuildContext context) {
    final e = home.entities[id];
    if (e == null) return const SizedBox.shrink();
    final hay = (e.attributes['current_temperature'] as num?)?.toDouble();
    final meta = (e.attributes['temperature'] as num?)?.toDouble();
    final paso = (e.attributes['target_temp_step'] as num?)?.toDouble() ?? .5;
    final si = e.state != 'off' && e.state != 'unavailable';
    void poner(double d) {
      if (meta == null) return;
      Tacto.toque();
      final minimo = (e.attributes['min_temp'] as num?)?.toDouble() ?? 7, maximo = (e.attributes['max_temp'] as num?)?.toDouble() ?? 35;
      unawaited(home.service('climate', 'set_temperature', {'entity_id': id, 'temperature': (meta + d).clamp(minimo, maximo)}));
    }

    Widget boton(IconData i, String nombre, double d) => Pressable(
          label: nombre,
          onTap: si ? () => poner(d) : null,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: si ? AureColors.dorado : AureColors.linea)),
            child: Icon(i, size: 20, color: si ? AureColors.crema : AureColors.grisOscuro),
          ),
        );
    return Container(
      height: 72,
      padding: const EdgeInsetsDirectional.fromSTEB(18, 0, 14, 0),
      decoration: BoxDecoration(color: AureColors.panelAlto, borderRadius: BorderRadius.circular(19)),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Tacto.encender();
                final modos = [for (final m in (e.attributes['hvac_modes'] as List? ?? const [])) m.toString()]..remove('off');
                final modo = si ? 'off' : (modos.contains('auto') ? 'auto' : modos.contains('heat_cool') ? 'heat_cool' : modos.firstOrNull ?? 'heat');
                unawaited(home.service('climate', 'set_hvac_mode', {'entity_id': id, 'hvac_mode': modo}));
              },
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(16, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    [if (hay != null) t('villa.ahora', {'n': grados(hay)}), if (!si) t('viva.apagada')].join('  ·  '),
                    style: sans(13, color: AureColors.gris),
                  ),
                ],
              ),
            ),
          ),
          boton(Icons.remove, t('villa.menos'), -paso),
          SizedBox(
            width: 70,
            child: Text(
              meta == null || !si ? '—' : '${grados(meta)}°',
              textAlign: TextAlign.center,
              style: serif(24, color: si ? AureColors.doradoClaro : AureColors.grisOscuro),
            ),
          ),
          boton(Icons.add, t('villa.mas'), paso),
        ],
      ),
    );
  }
}

/// La cámara de esa zona, en directo, con la hora encima.
class CamaraEstancia extends StatelessWidget {
  const CamaraEstancia({super.key, required this.home, required this.camara});

  final HaHome home;
  final HaEntity camara;

  @override
  Widget build(BuildContext context) {
    const sombra = [Shadow(color: Colors.black, blurRadius: 6)];
    return Pressable(
      label: camara.name,
      onTap: () => abrirCamaras(context, home),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CamaraVista(home: home, camara: camara.id),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x66000000), Color(0x00000000), Color(0x00000000), Color(0x99000000)],
                    stops: [0, .3, .6, 1],
                  ),
                ),
              ),
              PositionedDirectional(
                start: 14,
                bottom: 10,
                end: 14,
                child: Row(
                  children: [
                    const Icon(Icons.videocam_outlined, size: 18, color: AureColors.crema, shadows: sombra),
                    const SizedBox(width: 8),
                    Expanded(child: Text(camara.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(15, weight: FontWeight.w600).copyWith(shadows: sombra))),
                    const HoraCamara(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La hora con segundos, como la enseña una cámara de vigilancia.
class HoraCamara extends StatefulWidget {
  const HoraCamara({super.key});

  @override
  State<HoraCamara> createState() => _HoraCamaraState();
}

class _HoraCamaraState extends State<HoraCamara> {
  late final Timer _reloj = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _reloj.isActive;
  }

  @override
  void dispose() {
    _reloj.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String d(int n) => n.toString().padLeft(2, '0');
    final h = DateTime.now();
    return Text(
      '${d(h.hour)}:${d(h.minute)}:${d(h.second)}',
      textDirection: TextDirection.ltr,
      style: sans(13, color: AureColors.crema).copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
        shadows: const [Shadow(color: Colors.black, blurRadius: 6)],
      ),
    );
  }
}

/// Cerradura o alarma: dicen cómo están y se tocan para cambiarlas.
class BotonSeguridad extends StatelessWidget {
  const BotonSeguridad({super.key, required this.home, required this.e});

  final HaHome home;
  final HaEntity e;

  @override
  Widget build(BuildContext context) {
    final alarma = e.domain == 'alarm_control_panel';
    final segura = alarma ? e.state.startsWith('armed') : e.state == 'locked';
    final texto = alarma
        ? (segura ? t('villa.alarmaSi') : t('villa.alarmaNo'))
        : (segura ? t('villa.cerrada') : t('villa.abierta'));
    return Pressable(
      label: '${e.name}, $texto',
      onTap: () {
        if (alarma) {
          if (segura) {
            // Quitar la alarma pide su código: se hace en su sitio, no de un toque.
            Tacto.aviso();
            Avisos.mostrar(context, t('villa.alarmaCodigo'), icono: Icons.shield_outlined);
          } else {
            Tacto.confirmar();
            unawaited(home.service('alarm_control_panel', 'alarm_arm_home', {'entity_id': e.id}));
          }
          return;
        }
        unawaited(alternarApertura(context, home, e));
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        height: 66,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: segura || alarma ? AureColors.panelAlto : const Color(0xFF4A3212),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(
              alarma ? (segura ? Icons.shield : Icons.shield_outlined) : (segura ? Icons.lock_outline : Icons.lock_open),
              size: 22,
              color: AureColors.dorado,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(15, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(13, color: AureColors.gris)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bomba, riego, cascada, cargador…: lo que solo se enciende y se apaga.
class BotonAparato extends StatelessWidget {
  const BotonAparato({super.key, required this.home, required this.e});

  final HaHome home;
  final HaEntity e;

  static IconData icono(HaEntity e) {
    final n = '${e.id} ${e.attributes['icon'] ?? ''}'.toLowerCase();
    if (RegExp('riego|irrig|sprink').hasMatch(n)) return Icons.grass;
    if (RegExp('casc|water|bomba|pump|depur|jet|hidro').hasMatch(n)) return Icons.water;
    if (RegExp('carg|ev|charg').hasMatch(n)) return Icons.ev_station_outlined;
    if (RegExp('vent|fan|extr').hasMatch(n)) return Icons.air;
    if (RegExp('sauna|vapor|steam').hasMatch(n)) return Icons.hot_tub_outlined;
    if (RegExp('cafe|coffee').hasMatch(n)) return Icons.coffee_outlined;
    return Icons.power_settings_new;
  }

  @override
  Widget build(BuildContext context) {
    final si = aparatoEncendido(e);
    return Pressable(
      label: e.name,
      onTap: () => tocarAparato(context, home, e.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        height: 66,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: si ? AureColors.crema : AureColors.panelAlto, borderRadius: BorderRadius.circular(18)),
        child: Row(
          children: [
            Icon(icono(e), size: 22, color: si ? AureColors.negro : AureColors.dorado),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                e.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: sans(15, weight: FontWeight.w700, color: si ? AureColors.negro : AureColors.crema).copyWith(height: 1.2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// De dos en dos; si sobra uno, ocupa todo el ancho.
class DeDosEnDos extends StatelessWidget {
  const DeDosEnDos({super.key, required this.hijos});

  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final ancho = (c.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (i, h) in hijos.indexed) SizedBox(width: hijos.length.isOdd && i == hijos.length - 1 ? c.maxWidth : ancho, child: h),
          ],
        );
      });
}
