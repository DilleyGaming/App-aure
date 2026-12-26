import 'dart:async';

import 'package:flutter/material.dart';

import '../acento.dart';
import '../ha/ha_home.dart';
import '../i18n.dart';
import '../screens/mando_tele.dart';
import '../screens/rooms.dart';
import '../theme.dart';
import '../widgets/avisos.dart';
import '../widgets/color_luz.dart';
import '../widgets/common.dart';
import '../widgets/device_tile.dart';
import 'casa_viva_view.dart';
import 'luces_casa.dart';
import 'mandos_villa.dart';
import 'panel_estancia.dart';
import 'tele.dart';
import 'vivienda.dart';
import 'vivo.dart';

const naranjaAire = Color(0xFFE8742C);

bool aparatoEncendido(HaEntity? e) {
  if (e == null) return false;
  if (e.domain == 'light') return Vivo.i.encendida(e);
  if (e.domain == 'remote') return TeleViva.encendida(e);
  if (e.domain == 'media_player') return !const {'off', 'standby', 'unavailable', 'unknown'}.contains(e.state);
  return e.isOn;
}

/// Tocar un aparato en la imagen: se enciende o se apaga el de verdad.
void tocarAparato(BuildContext context, HaHome home, String id) {
  final e = home.entities[id];
  if (e == null || e.state == 'unavailable') {
    Tacto.aviso();
    Avisos.mostrar(context, t('viva.sinSenal'), icono: Icons.wifi_off);
    return;
  }
  if (e.domain == 'cover' || e.domain == 'lock') {
    unawaited(alternarApertura(context, home, e));
    return;
  }
  Tacto.encender();
  if (e.domain == 'light') {
    Vivo.i.alternar(home, e);
  } else if (e.domain == 'remote') {
    unawaited(TeleViva.poner(home, id, !TeleViva.encendida(e)));
  } else if (e.domain == 'media_player') {
    unawaited(home.service('media_player', aparatoEncendido(e) ? 'turn_off' : 'turn_on', {'entity_id': id}));
  } else if (AireCaliente.es(home, id)) {
    unawaited(aparatoEncendido(e) ? AireCaliente.apagar(home, id) : AireCaliente.encender(context, home, id));
  } else {
    unawaited(home.toggle(e));
  }
}

/// Lo que se dice bajo el nombre de la habitación.
String estadoEstancia(HaHome home, Estancia e) {
  final partes = <String>[];
  for (final c in e.mandos) {
    final a = home.entities[c.entidad];
    if (a == null || !aparatoEncendido(a)) continue;
    if (c.tipo == TipoCapa.luz) {
      partes.add(e.luces.length == 1 ? t('viva.luzAl', {'n': '${(Vivo.i.nivel(a) * 100).round()}'}) : a.name);
    } else if (c.tipo == TipoCapa.tele) {
      partes.add(TeleViva.puesto(home, c.entidad)?.nombre ?? t('viva.tele'));
    } else if (c.tipo == TipoCapa.aire) {
      final q = AireCaliente.quedan(c.entidad!);
      partes.add(q == null ? t('viva.aire') : t('viva.apagaEn', {'n': '$q'}));
    } else {
      partes.add(a.name);
    }
  }
  if (partes.isEmpty) return t('viva.apagado');
  if (partes.length > 2) return t('viva.variasLuces', {'n': '${partes.length}'});
  return partes.join('  ·  ');
}

/// Mandos de una habitación: sus luces, el color, la tele y el aire caliente.
class MandosEstancia extends StatelessWidget {
  const MandosEstancia({super.key, required this.home, required this.vivienda, required this.estancia});

  final HaHome home;
  final Vivienda vivienda;
  final Estancia estancia;

  @override
  Widget build(BuildContext context) {
    // En una casa grande, una cosa cada vez.
    if (vivienda.grande) return PanelFunciones(key: ValueKey('fun-${estancia.id}'), home: home, vivienda: vivienda, estancia: estancia);
    return ListenableBuilder(
      listenable: Listenable.merge([home, Vivo.i, AireCaliente.cambios]),
      builder: (context, _) {
        final luces = [
          for (final c in estancia.luces)
            if (home.entities[c.entidad] != null) home.entities[c.entidad]!,
        ];
        final deColor = luces.where(luzConColor).toList();
        final tele = estancia.capas.where((c) => c.tipo == TipoCapa.tele).firstOrNull;
        final aire = estancia.capas.where((c) => c.tipo == TipoCapa.aire).firstOrNull;
        final fuego = estancia.capas.where((c) => c.tipo == TipoCapa.fuego).firstOrNull;
        final hijos = <Widget>[
          // Con muchas luces, ambientes de un toque y cada una en su lista.
          if (luces.length > 2)
            PanelLuces(key: ValueKey('luces-${estancia.id}'), home: home, estancia: estancia)
          else
            for (final l in luces) BarraLuz(key: ValueKey(l.id), home: home, luz: l),
          // El color se aplica a lo que está encendido; con todo apagado, a todas.
          if (deColor.isNotEmpty && luces.length <= 2) ColoresLuz(home: home, luces: deColor.any(Vivo.i.encendida) ? deColor.where(Vivo.i.encendida).toList() : deColor),
          if (aire != null && home.entities[aire.entidad] != null) TarjetaAire(home: home, id: aire.entidad!),
          if (fuego != null) _Boton(texto: t('viva.chimenea'), icono: Icons.local_fire_department_outlined, activo: aparatoEncendido(home.entities[fuego.entidad]), alTocar: () => tocarAparato(context, home, fuego.entidad!)),
          if (tele != null)
            Row(
              children: [
                Expanded(
                  child: _Boton(
                    texto: TeleViva.puesto(home, tele.entidad)?.nombre ?? t('viva.tele'),
                    icono: TeleViva.puesto(home, tele.entidad)?.logo ?? Icons.tv,
                    talla: TeleViva.puesto(home, tele.entidad)?.enLinea ?? 20,
                    activo: aparatoEncendido(home.entities[tele.entidad]),
                    alTocar: () => tocarAparato(context, home, tele.entidad!),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Boton(
                    texto: t('viva.mando'),
                    icono: Icons.settings_remote_outlined,
                    alTocar: () => abrirMandoTele(context, home),
                  ),
                ),
              ],
            ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, h) in hijos.indexed) ...[if (i > 0) const SizedBox(height: 10), h],
          ],
        );
      },
    );
  }
}

class _Boton extends StatelessWidget {
  const _Boton({required this.texto, required this.icono, required this.alTocar, this.activo = false, this.talla = 20});

  final String texto;
  final IconData icono;
  final double talla;
  final VoidCallback alTocar;
  final bool activo;

  @override
  Widget build(BuildContext context) => Pressable(
        label: texto,
        onTap: alTocar,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: activo ? AureColors.crema : AureColors.panelAlto,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: talla, color: activo ? AureColors.negro : AureColors.dorado),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  texto,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(15, weight: FontWeight.w600, color: activo ? AureColors.negro : AureColors.crema),
                ),
              ),
            ],
          ),
        ),
      );
}

/// Barra que se arrastra para la intensidad; un toque enciende o apaga.
class BarraLuz extends StatelessWidget {
  const BarraLuz({super.key, required this.home, required this.luz});

  final HaHome home;
  final HaEntity luz;

  @override
  Widget build(BuildContext context) {
    final v = Vivo.i.nivel(luz);
    final sinSenal = luz.state == 'unavailable';
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Semantics(
      slider: true,
      label: luz.name,
      value: '${(v * 100).round()} %',
      increasedValue: '${((v + .1).clamp(0.0, 1.0) * 100).round()} %',
      decreasedValue: '${((v - .1).clamp(0.0, 1.0) * 100).round()} %',
      onIncrease: () => Vivo.i.brillo(home, luz, v + .1),
      onDecrease: () => Vivo.i.brillo(home, luz, v - .1),
      onTap: () => tocarAparato(context, home, luz.id),
      child: LayoutBuilder(builder: (context, c) {
        double de(double x) => (rtl ? 1 - x / c.maxWidth : x / c.maxWidth).clamp(0.0, 1.0).toDouble();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => tocarAparato(context, home, luz.id),
          onHorizontalDragUpdate: sinSenal ? null : (d) => Vivo.i.brillo(home, luz, de(d.localPosition.dx), fin: false),
          onHorizontalDragEnd: sinSenal
              ? null
              : (_) {
                  Tacto.toque();
                  Vivo.i.brillo(home, luz, Vivo.i.nivel(luz));
                },
          child: Container(
            height: 60,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: AureColors.panelAlto, borderRadius: BorderRadius.circular(19)),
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
                      color: Color.lerp(const Color(0xFF17161A), Vivo.i.color(luz), .62),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(luz.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _sombra(sans(16, weight: FontWeight.w700))),
                      ),
                      Text(
                        sinSenal ? t('viva.sinSenalCorto') : (v > .01 ? '${(v * 100).round()} %' : t('viva.apagada')),
                        style: _sombra(sans(16, weight: FontWeight.w700)),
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

/// Seis colores listos y cualquier otro en la barra de tonos.
class ColoresLuz extends StatefulWidget {
  const ColoresLuz({super.key, required this.home, required this.luces});

  final HaHome home;
  final List<HaEntity> luces;

  @override
  State<ColoresLuz> createState() => _ColoresLuzState();
}

class _ColoresLuzState extends State<ColoresLuz> {
  static const _lista = <(String, Color, double, double)>[
    // nombre, muestra, tono, saturación (tono negativo: blanco en kelvin)
    ('luz.calida', Color(0xFFFFC98A), -2700, 0),
    ('luz.fria', Color(0xFFF1F5FF), -5500, 0),
    ('luz.azul', Color(0xFF2F7BFF), 220, .95),
    ('viva.violeta', Color(0xFF9A55FF), 264, .85),
    ('luz.rojo', Color(0xFFFF4438), 4, .95),
    ('luz.verde', Color(0xFF3FD977), 140, .8),
  ];

  double? _tono;

  void _poner(double h, double s) {
    Tacto.confirmar();
    for (final l in widget.luces) {
      if (h < 0) {
        luzConBlanco(l) ? Vivo.i.blanco(widget.home, l, -h) : Vivo.i.tono(widget.home, l, h > -4000 ? 30 : 215, h > -4000 ? .46 : .06);
      } else {
        Vivo.i.tono(widget.home, l, h, s);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final actual = HSVColor.fromColor(Vivo.i.color(widget.luces.first));
    final encendida = widget.luces.any(Vivo.i.encendida);
    bool elegido(Color c) {
      final h = HSVColor.fromColor(c);
      final d = (h.hue - actual.hue).abs();
      return encendida && (h.saturation - actual.saturation).abs() < .22 && ((d > 180 ? 360 - d : d) < 12 || h.saturation < .1);
    }

    return SinFiltroAcento(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final (clave, color, h, s) in _lista)
                Semantics(
                  button: true,
                  selected: elegido(color),
                  label: t(clave),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _poner(h, s),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      width: 48,
                      height: 48,
                      padding: EdgeInsets.all(elegido(color) ? 5 : 7),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: elegido(color) ? AureColors.crema : Colors.transparent, width: 2),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: color, border: Border.all(color: Colors.white24)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          LayoutBuilder(builder: (context, c) {
            double de(double x) => (x / c.maxWidth).clamp(0.0, 1.0) * 360;
            final h = _tono ?? actual.hue;
            void mover(double x, bool fin) {
              setState(() => _tono = fin ? null : de(x));
              for (final l in widget.luces) {
                Vivo.i.tono(widget.home, l, fin ? h : de(x), .95, fin: fin);
              }
            }

            return Semantics(
              slider: true,
              label: t('luz.tono'),
              value: '${h.round()}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  for (final l in widget.luces) {
                    Vivo.i.tono(widget.home, l, de(d.localPosition.dx), .95);
                  }
                },
                onHorizontalDragUpdate: (d) => mover(d.localPosition.dx, false),
                onHorizontalDragEnd: (_) => mover(0, true),
                child: SizedBox(
                  height: 42,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Container(
                        height: 14,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(7),
                          gradient: LinearGradient(colors: [
                            for (var x = 0; x <= 360; x += 30) HSVColor.fromAHSV(1, (x % 360).toDouble(), 1, 1).toColor(),
                          ]),
                        ),
                      ),
                      Positioned(
                        left: (h / 360 * c.maxWidth - 14).clamp(0.0, c.maxWidth - 28).toDouble(),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                            boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 8)],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// El calefactor del baño: nunca se queda encendido sin límite.
/// El apagado lo lleva la casa (un guion de Home Assistant), no el móvil: funciona aunque se cierre la app.
class AireCaliente {
  AireCaliente._();

  static const guion = 'aure_aire_caliente';
  static final cambios = ValueNotifier<int>(0);
  static final Map<String, DateTime> _hasta = {};
  static int minutos = 20;

  static bool es(HaHome home, String id) {
    final v = Viviendas.i.para(home);
    return v != null && v.estancias.any((e) => e.capas.any((c) => c.tipo == TipoCapa.aire && c.entidad == id));
  }

  static int? quedan(String id) {
    final h = _hasta[id];
    if (h == null) return null;
    final s = h.difference(DateTime.now()).inSeconds;
    return s <= 0 ? null : (s / 60).ceil();
  }

  static Map<String, dynamic> configuracion(String id) => {
        'alias': 'Auré: aire caliente con apagado automático',
        'description': 'Creado por la app Auré. Enciende el calefactor y lo apaga solo.',
        'mode': 'restart',
        'fields': {
          'minutos': {'name': 'Minutos', 'default': 20},
        },
        'sequence': [
          {'action': 'switch.turn_on', 'target': {'entity_id': id}},
          {'delay': {'minutes': '{{ minutos | default(20) | int }}'}},
          {'action': 'switch.turn_off', 'target': {'entity_id': id}},
        ],
      };

  static Future<void> encender(BuildContext context, HaHome home, String id) async {
    final bien = await encenderSin(home, id);
    // Sin apagado automático no se enciende desde aquí: es un calefactor.
    if (!bien && context.mounted) Avisos.mostrar(context, t('viva.aireSinGuion'), icono: Icons.shield_outlined);
  }

  /// Enciende con apagado automático. Devuelve false si la casa no lo puede garantizar.
  static Future<bool> encenderSin(HaHome home, String id) async {
    var listo = home.entities.containsKey('script.$guion');
    if (!listo && home.esAdmin) {
      listo = await home.guardarScript(guion, configuracion(id));
      // La casa necesita un momento para dar de alta el guion nuevo.
      if (listo) await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    if (!listo) return false;
    final bien = await home.service('script', 'turn_on', {
      'entity_id': 'script.$guion',
      'variables': {'minutos': minutos},
    });
    if (bien) {
      _hasta[id] = DateTime.now().add(Duration(minutes: minutos));
      cambios.value++;
    }
    return bien;
  }

  static Future<void> apagar(HaHome home, String id) async {
    _hasta.remove(id);
    if (home.entities.containsKey('script.$guion')) {
      await home.service('script', 'turn_off', {'entity_id': 'script.$guion'});
    }
    await home.service('switch', 'turn_off', {'entity_id': id});
    cambios.value++;
  }
}

class TarjetaAire extends StatelessWidget {
  const TarjetaAire({super.key, required this.home, required this.id});

  final HaHome home;
  final String id;

  /// Vatios que marca el enchufe, si los da.
  String? _vatios() {
    final base = 'sensor.${id.split('.').last}';
    for (final e in home.entities.values) {
      if (e.id.startsWith(base) && e.attributes['unit_of_measurement'] == 'W') {
        final w = double.tryParse(e.state);
        if (w != null) return '${w.round()} W';
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final e = home.entities[id]!;
    final si = e.isOn;
    final q = AireCaliente.quedan(id);
    final w = si ? _vatios() : null;
    final texto = e.state == 'unavailable'
        ? t('viva.sinSenal')
        : si
            ? [q == null ? t('viva.calentando') : t('viva.quedan', {'n': '$q'}), if (w != null) w].join('  ·  ')
            : t('viva.aireSolo');
    return Column(
      children: [
        Pressable(
          label: t('viva.aire'),
          onTap: () => tocarAparato(context, home, id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 500),
            padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
            decoration: BoxDecoration(
              color: si ? const Color(0xFF4A2312) : AureColors.panelAlto,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t('viva.aire'), style: sans(18, weight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(texto, style: sans(14, color: const Color(0xFFDFD2C0))),
                    ],
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  width: 62,
                  height: 36,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: si ? naranjaAire : const Color(0xFF48444C), borderRadius: BorderRadius.circular(18)),
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    alignment: si ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(shape: BoxShape.circle, color: AureColors.crema),
                      child: SizedBox(width: 28, height: 28),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final (i, m) in const [10, 20, 30].indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Pressable(
                  label: '$m min',
                  onTap: () {
                    AireCaliente.minutos = m;
                    AireCaliente.cambios.value++;
                    if (si) unawaited(AireCaliente.encender(context, home, id));
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AireCaliente.minutos == m ? AureColors.crema : Colors.transparent,
                      borderRadius: BorderRadius.circular(23),
                      border: Border.all(color: AireCaliente.minutos == m ? AureColors.crema : const Color(0x42F4EEE3)),
                    ),
                    child: Text('$m min', style: sans(15, weight: FontWeight.w600, color: AireCaliente.minutos == m ? AureColors.negro : AureColors.crema)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Aparatos de esa habitación que no salen en la imagen (clima, persianas, otros enchufes…).
List<HaEntity> otrosAparatos(HaHome home, Vivienda v, Estancia e) {
  final area = v.areaDe(home, e);
  if (area == null) return const [];
  // En una villa, sus mandos ya enseñan todo menos lo que sea raro.
  final yaEstan = v.grande ? const {'cover', 'climate', 'switch', 'fan', 'media_player', 'lock', 'alarm_control_panel', 'camera'} : const <String>{};
  final suyos = {for (final c in e.mandos) c.entidad};
  // La tele ya tiene su botón y su mando: no hace falta repetirla como reproductor.
  final teles = [for (final c in e.capas) if (c.tipo == TipoCapa.tele && c.entidad != null) c.entidad!.split('.').last];
  return [
    for (final a in home.inArea(area))
      if (!suyos.contains(a.id) && !yaEstan.contains(a.domain) && !(a.domain == 'media_player' && teles.any(a.id.split('.').last.startsWith))) a,
  ];
}

class TodoEstancia extends StatelessWidget {
  const TodoEstancia({super.key, required this.home, required this.vivienda, required this.estancia});

  final HaHome home;
  final Vivienda vivienda;
  final Estancia estancia;

  @override
  Widget build(BuildContext context) {
    final area = vivienda.areaDe(home, estancia);
    if (area == null || otrosAparatos(home, vivienda, estancia).isEmpty) return const SizedBox(height: 10);
    return Center(
      child: TextButton(
        onPressed: () => abrirHabitacion(context, home, Habitacion(area, home.areaName(area) ?? estancia.nombre, home.inArea(area))),
        child: Text(t('viva.todo', {'h': estancia.nombre}), style: sans(15, color: AureColors.dorado)),
      ),
    );
  }
}

/// En la tablet, los mandos de la habitación que se está viendo van a su lado, sin tapar la imagen.
class PanelEstancia extends StatelessWidget {
  const PanelEstancia({super.key, required this.home, required this.vivienda, required this.estancia});

  final HaHome home;
  final Vivienda vivienda;
  final Estancia estancia;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: home,
      builder: (context, _) {
        final otros = otrosAparatos(home, vivienda, estancia);
        return ListView(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 40),
          children: [
            MandosEstancia(key: ValueKey(estancia.id), home: home, vivienda: vivienda, estancia: estancia),
            if (otros.isNotEmpty) const SizedBox(height: 22),
            for (final a in otros)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: DeviceTile(key: ValueKey(a.id), entity: a, home: home),
              ),
            if (!vivienda.grande) ...[const SizedBox(height: 22), TarjetaLucesCasa(home: home)],
            const SizedBox(height: 26),
            EscenasEnPareja(home: home, columnas: 3),
          ],
        );
      },
    );
  }
}
