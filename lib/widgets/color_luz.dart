import 'package:flutter/material.dart';

import '../acento.dart';
import '../ha/ha_home.dart';
import '../i18n.dart';
import '../theme.dart';
import 'common.dart';
import 'hoja.dart';

/// Qué sabe hacer una luz: cambiar de color, de blanco (cálido/frío) o solo de brillo.
bool luzConColor(HaEntity e) {
  final modos = (e.attributes['supported_color_modes'] as List?)?.map((m) => m.toString()) ?? const <String>[];
  return modos.any((m) => const {'hs', 'xy', 'rgb', 'rgbw', 'rgbww'}.contains(m));
}

bool luzConBlanco(HaEntity e) {
  final modos = (e.attributes['supported_color_modes'] as List?)?.map((m) => m.toString()) ?? const <String>[];
  return modos.any((m) => const {'color_temp', 'rgbww'}.contains(m));
}

/// Color que tiene ahora la luz (para el puntito de la tarjeta).
Color colorActual(HaEntity e) {
  final rgb = e.rgb;
  if (rgb != null) return rgb;
  final k = (e.attributes['color_temp_kelvin'] as num?)?.toDouble();
  if (k != null) return colorDeKelvin(k);
  return const Color(0xFFFFD9A0);
}

/// Aproximación del color de un blanco según su temperatura (2000 K ámbar → 6500 K azulado).
Color colorDeKelvin(double k) {
  final t = ((k - 2000) / 4500).clamp(0.0, 1.0);
  return Color.lerp(const Color(0xFFFFB25E), const Color(0xFFDDE8FF), t)!;
}

/// Colores elegidos para que cualquier combinación quede bonita en casa.
const _paleta = <(String, double, double)>[
  // (clave del nombre, tono 0-360, saturación 0-100)
  ('luz.ambar', 33, 85),
  ('luz.coral', 12, 70),
  ('luz.rojo', 0, 95),
  ('luz.rosa', 330, 55),
  ('luz.lavanda', 270, 45),
  ('luz.azul', 220, 85),
  ('luz.turquesa', 180, 75),
  ('luz.verde', 130, 70),
];

/// Hoja para elegir el color, el blanco y el brillo de una luz.
Future<void> abrirColorLuz(BuildContext context, HaHome home, String id) {
  return abrirHoja<void>(context, builder: (hoja) => _ColorLuz(home: home, id: id));
}

class _ColorLuz extends StatefulWidget {
  const _ColorLuz({required this.home, required this.id});

  final HaHome home;
  final String id;

  @override
  State<_ColorLuz> createState() => _ColorLuzState();
}

class _ColorLuzState extends State<_ColorLuz> {
  // Mientras arrastras, enseñamos el valor del dedo; al soltar, el de la casa.
  double? _brillo;
  double? _kelvin;
  double? _tono;
  double? _saturacion;

  HaEntity? get _luz => widget.home.entities[widget.id];

  Future<void> _enviar(Map<String, dynamic> datos) =>
      widget.home.service('light', 'turn_on', {'entity_id': widget.id, ...datos});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.home,
      builder: (context, _) {
        final e = _luz;
        if (e == null) return const SizedBox.shrink();
        final conColor = luzConColor(e);
        final conBlanco = luzConBlanco(e);
        final hs = e.attributes['hs_color'];
        final tonoCasa = hs is List && hs.length == 2 ? (hs[0] as num).toDouble() : 33.0;
        final satCasa = hs is List && hs.length == 2 ? (hs[1] as num).toDouble() : 80.0;
        final minK = (e.attributes['min_color_temp_kelvin'] as num?)?.toDouble() ?? 2200;
        final maxK = (e.attributes['max_color_temp_kelvin'] as num?)?.toDouble() ?? 6500;
        final kCasa = ((e.attributes['color_temp_kelvin'] as num?)?.toDouble() ?? 2700).clamp(minK, maxK);
        final brillo = _brillo ?? (e.isOn ? e.brightness : 0.0);
        final tono = _tono ?? tonoCasa;
        final sat = _saturacion ?? satCasa;
        final kelvin = _kelvin ?? kCasa;
        final enColor = const {'hs', 'xy', 'rgb', 'rgbw', 'rgbww'}.contains(e.attributes['color_mode']);
        final vista = !e.isOn
            ? AureColors.panelAlto
            : (_tono != null || _saturacion != null)
                ? HSVColor.fromAHSV(1, tono, sat / 100, 1).toColor()
                : (_kelvin != null ? colorDeKelvin(kelvin) : colorActual(e));

        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AsaHoja(),
                const SizedBox(height: 6),
                Row(
                  children: [
                    // La luz tal y como se ve, con su color real.
                    SinFiltroAcento(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: vista,
                          boxShadow: e.isOn
                              ? [BoxShadow(color: vista.withValues(alpha: 0.6), blurRadius: 26, spreadRadius: 2)]
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(child: Text(e.name, style: serif(24), maxLines: 2)),
                    AureToggle(value: e.isOn, onChanged: (_) => widget.home.toggle(e)),
                  ],
                ),
                const SizedBox(height: 22),
                _etiqueta(t('luz.brillo'), '${(brillo * 100).round()} %'),
                Slider(
                  value: brillo.clamp(0.0, 1.0),
                  onChanged: (v) => setState(() => _brillo = v),
                  onChangeEnd: (v) async {
                    await _enviar({'brightness_pct': (v * 100).round().clamp(1, 100)});
                    if (mounted) setState(() => _brillo = null);
                  },
                ),
                if (conBlanco) ...[
                  const SizedBox(height: 14),
                  _etiqueta(t('luz.blanco'), '${kelvin.round()} K'),
                  const SizedBox(height: 8),
                  _Degradado(
                    colores: [colorDeKelvin(minK), colorDeKelvin((minK + maxK) / 2), colorDeKelvin(maxK)],
                    valor: (kelvin - minK) / (maxK - minK),
                    activo: !enColor && e.isOn,
                    alMover: (f) => setState(() => _kelvin = minK + f * (maxK - minK)),
                    alSoltar: (f) async {
                      await _enviar({'color_temp_kelvin': (minK + f * (maxK - minK)).round()});
                      if (mounted) setState(() => _kelvin = null);
                    },
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (clave, k) in [('luz.calida', 2700.0), ('luz.neutra', 4000.0), ('luz.fria', 5500.0)])
                        ActionChip(
                          label: Text(t(clave), style: sans(13)),
                          onPressed: () {
                            Tacto.toque();
                            _enviar({'color_temp_kelvin': k.clamp(minK, maxK).round()});
                          },
                        ),
                    ],
                  ),
                ],
                if (conColor) ...[
                  const SizedBox(height: 20),
                  _etiqueta(t('luz.colores'), ''),
                  const SizedBox(height: 10),
                  SinFiltroAcento(
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final (clave, h, s) in _paleta)
                          Tooltip(
                            message: t(clave),
                            child: Pressable(
                              label: t(clave),
                              onTap: () {
                                Tacto.confirmar();
                                _enviar({'hs_color': [h, s]});
                              },
                              child: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: HSVColor.fromAHSV(1, h, s / 100, 1).toColor(),
                                  border: Border.all(
                                    color: enColor && (tonoCasa - h).abs() < 8 ? Colors.white : Colors.white24,
                                    width: enColor && (tonoCasa - h).abs() < 8 ? 2.5 : 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  _etiqueta(t('luz.tono'), ''),
                  const SizedBox(height: 8),
                  _Degradado(
                    colores: [
                      for (var h = 0; h <= 360; h += 30) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
                    ],
                    valor: tono / 360,
                    activo: enColor && e.isOn,
                    alMover: (f) => setState(() => _tono = f * 360),
                    alSoltar: (f) async {
                      await _enviar({'hs_color': [f * 360, sat]});
                      if (mounted) setState(() => _tono = null);
                    },
                  ),
                  const SizedBox(height: 16),
                  _etiqueta(t('luz.intensidad'), '${sat.round()} %'),
                  const SizedBox(height: 8),
                  _Degradado(
                    colores: [Colors.white, HSVColor.fromAHSV(1, tono, 1, 1).toColor()],
                    valor: sat / 100,
                    activo: enColor && e.isOn,
                    alMover: (f) => setState(() => _saturacion = f * 100),
                    alSoltar: (f) async {
                      await _enviar({'hs_color': [tono, f * 100]});
                      if (mounted) setState(() => _saturacion = null);
                    },
                  ),
                ],
                if (!conColor && !conBlanco) ...[
                  const SizedBox(height: 12),
                  Text(t('luz.soloBrillo'), style: sans(13, color: AureColors.grisOscuro)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _etiqueta(String texto, String valor) => Row(
        children: [
          Expanded(child: Text(texto, style: sans(13, color: AureColors.dorado, spacing: 0.5))),
          Text(valor, style: sans(13, color: AureColors.gris)),
        ],
      );
}

/// Barra de color que se arrastra (blancos, tonos o intensidad), con un tirador redondo.
class _Degradado extends StatelessWidget {
  const _Degradado({
    required this.colores,
    required this.valor,
    required this.activo,
    required this.alMover,
    required this.alSoltar,
  });

  final List<Color> colores;
  final double valor;
  final bool activo;
  final ValueChanged<double> alMover;
  final ValueChanged<double> alSoltar;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final ancho = c.maxWidth;
        double fraccion(double x) => (x / ancho).clamp(0.0, 1.0);
        final v = valor.clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => alSoltar(fraccion(d.localPosition.dx)),
          onHorizontalDragUpdate: (d) => alMover(fraccion(d.localPosition.dx)),
          onHorizontalDragEnd: (_) => alSoltar(v),
          child: SinFiltroAcento(
            child: SizedBox(
              height: 34,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 22,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: LinearGradient(colors: colores),
                    ),
                  ),
                  Positioned(
                    left: (v * (ancho - 30)).clamp(0.0, ancho - 30),
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: activo ? 1 : 0.55,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          border: Border.all(color: Colors.black26),
                          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 6)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
