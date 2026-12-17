import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';

import 'acento.dart';

/// Colores de la marca Auré.
class AureColors {
  AureColors._();

  static Color _tema(Color base) => colorConAcento(base, AcentoStore.i.acento);

  static Color get negro => _tema(const Color(0xFF0E0E10));
  static Color get panel => _tema(const Color(0xFF16151A));
  static Color get panelAlto => _tema(const Color(0xFF1E1D23));
  static Color get linea => _tema(const Color(0x2ED4B57A));
  static Color get dorado => _tema(const Color(0xFFD4B57A));
  static Color get doradoClaro => _tema(const Color(0xFFF1DDB2));
  static Color get crema => _tema(const Color(0xFFF4EEE3));
  static Color get gris => _tema(const Color(0xFFB8AE9C));
  static Color get grisOscuro => _tema(const Color(0xFF7D7568));
  static Color get calido => _tema(const Color(0xFFE9C989));

  /// Estados críticos no forman parte de la paleta decorativa.
  static const alertaCritica = Color(0xFFFF5252);
  static const alertaAdvertencia = Color(0xFFFF9800);

  /// Color de los pictogramas de marcas/servicios. No cambia con la casa.
  static const marcaServicio = Color(0xFFD4B57A);
}

const _pesos = [
  FontWeight.w100, FontWeight.w200, FontWeight.w300, FontWeight.w400, FontWeight.w500,
  FontWeight.w600, FontWeight.w700, FontWeight.w800, FontWeight.w900,
];

/// Grosor numérico (100-900) para las fuentes variables.
double _peso(FontWeight w) {
  final i = _pesos.indexOf(w);
  return (i < 0 ? 4 : i + 1) * 100.0;
}

/// Bodoni Moda (incluida en la app). El tamaño óptico se ajusta para que los
/// trazos finos no desaparezcan en tamaños medianos y pequeños.
TextStyle serif(
  double size, {
  Color? color,
  FontWeight weight = FontWeight.w500,
  double height = 1.18,
}) {
  final optico = (size * 0.55).clamp(10.0, 40.0);
  return TextStyle(
    fontFamily: 'BodoniModa',
    fontFamilyFallback: const ['Georgia', 'Times New Roman', 'Noto Serif'],
    fontSize: size,
    color: color ?? AureColors.crema,
    fontWeight: weight,
    height: height,
    fontVariations: [FontVariation('wght', _peso(weight)), FontVariation('opsz', optico)],
  );
}

/// Manrope (incluida en la app) para textos.
TextStyle sans(
  double size, {
  Color? color,
  FontWeight weight = FontWeight.w400,
  double spacing = 0,
}) {
  return TextStyle(
    fontFamily: 'Manrope',
    fontSize: size,
    color: color ?? AureColors.crema,
    fontWeight: weight,
    letterSpacing: spacing,
    fontVariations: [FontVariation('wght', _peso(weight))],
  );
}

/// La palabra AURÉ con su letra de marca (Jost fina).
TextStyle marca(double size, {Color? color, double spacing = 8}) {
  return TextStyle(
    fontFamily: 'Jost',
    fontSize: size,
    color: color ?? AureColors.crema,
    letterSpacing: spacing,
    fontWeight: FontWeight.w300,
    fontVariations: const [FontVariation('wght', 300)],
  );
}

ThemeData aureTheme() {
  final base = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Manrope');
  return base.copyWith(
    scaffoldBackgroundColor: AureColors.negro,
    colorScheme: ColorScheme.dark(
      primary: AureColors.dorado,
      onPrimary: AureColors.negro,
      secondary: AureColors.dorado,
      surface: AureColors.panel,
      onSurface: AureColors.crema,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: AureColors.crema,
      displayColor: AureColors.crema,
      fontFamily: 'Manrope',
    ),
    splashFactory: InkRipple.splashFactory,
    sliderTheme: SliderThemeData(
      activeTrackColor: AureColors.dorado,
      inactiveTrackColor: AureColors.dorado.withValues(alpha: 0.20),
      thumbColor: AureColors.doradoClaro,
      overlayColor: AureColors.dorado.withValues(alpha: 0.13),
      trackHeight: 3,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: AureColors.dorado,
      selectionColor: AureColors.dorado.withValues(alpha: 0.33),
      selectionHandleColor: AureColors.dorado,
    ),
  );
}

/// Tarjeta oscura con borde fino; si está activa, brilla en dorado.
BoxDecoration aureCard({bool active = false, double radius = 20}) {
  return BoxDecoration(
    color: AureColors.panel,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: active ? AureColors.dorado.withValues(alpha: 0.65) : AureColors.linea,
    ),
    boxShadow: active
        ? [BoxShadow(color: AureColors.dorado.withValues(alpha: 0.12), blurRadius: 28)]
        : const [],
  );
}

/// El símbolo de Auré (casa mayordomo) desde los archivos del logo.
Widget aureLogo({double size = 40, bool dark = false}) {
  return Image.asset(
    dark ? 'assets/logo/aure_simbolo_negro_1024.png' : 'assets/logo/aure_simbolo_dorado_1024.png',
    width: size,
    height: size,
    errorBuilder: (context, error, stack) => SizedBox(width: size, height: size),
  );
}
