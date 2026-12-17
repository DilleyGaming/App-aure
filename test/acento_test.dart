import 'package:flutter/material.dart';
import 'package:flutter_application_1/acento.dart';
import 'package:flutter_application_1/theme.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() {
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform({});
  });

  tearDown(() async {
    await AcentoStore.i.cambiar(Acento.champan);
  });

  group('paletas semánticas', () {
    for (final muestra in muestrasAcento) {
      final (acento, _, fondoEsperado, acentoEsperado) = muestra;

      test('${acento.name} transforma la paleta de interfaz', () async {
        await AcentoStore.i.cambiar(acento);

        expect(_distancia(AureColors.negro, fondoEsperado), lessThanOrEqualTo(2));
        expect(_distancia(AureColors.dorado, acentoEsperado), lessThanOrEqualTo(2));
        expect(_contraste(AureColors.crema, AureColors.negro), greaterThan(8));
        expect(_contraste(AureColors.crema, AureColors.panel), greaterThan(7));
        expect(_contraste(AureColors.panel, AureColors.negro), greaterThan(1.02));
      });
    }

    test('esmeralda y azul dejan de conservar el oro original', () async {
      const oroOriginal = Color(0xFFD4B57A);
      await AcentoStore.i.cambiar(Acento.esmeralda);
      final esmeralda = AureColors.dorado;
      await AcentoStore.i.cambiar(Acento.azul);
      final azul = AureColors.dorado;

      expect(_verde(esmeralda), greaterThan(_rojo(esmeralda) + 100));
      expect(_azul(azul), greaterThan(_rojo(azul) + 150));
      expect(_distancia(esmeralda, oroOriginal), greaterThan(150));
      expect(_distancia(azul, oroOriginal), greaterThan(200));
    });
  });

  testWidgets('esmeralda no tiñe contenido real ni colores de alerta', (tester) async {
    const camara = Color(0xFF2A72D4);
    const timbre = Color(0xFF7C3AED);
    const multimedia = Color(0xFFE91E63);
    const logoServicio = Color(0xFF1DB954);
    const fotoPerfil = Color(0xFF00BCD4);

    await AcentoStore.i.cambiar(Acento.esmeralda);
    await tester.pumpWidget(
      const MaterialApp(
        home: FiltroAcento(
          child: Column(
            children: [
              ColoredBox(key: ValueKey('camara'), color: camara),
              ColoredBox(key: ValueKey('timbre'), color: timbre),
              ColoredBox(key: ValueKey('multimedia'), color: multimedia),
              ColoredBox(key: ValueKey('logo-servicio'), color: logoServicio),
              ColoredBox(key: ValueKey('foto-perfil'), color: fotoPerfil),
              ColoredBox(key: ValueKey('alerta-critica'), color: AureColors.alertaCritica),
              ColoredBox(key: ValueKey('alerta-advertencia'), color: AureColors.alertaAdvertencia),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(ColorFiltered), findsNothing,
        reason: 'La paleta se aplica a colores de UI, nunca a píxeles del árbol.');
    expect(_color(tester, 'camara'), camara);
    expect(_color(tester, 'timbre'), timbre);
    expect(_color(tester, 'multimedia'), multimedia);
    expect(_color(tester, 'logo-servicio'), logoServicio);
    expect(_color(tester, 'foto-perfil'), fotoPerfil);
    expect(_color(tester, 'alerta-critica'), AureColors.alertaCritica);
    expect(_color(tester, 'alerta-advertencia'), AureColors.alertaAdvertencia);
    expect(AureColors.dorado, isNot(const Color(0xFFD4B57A)),
        reason: 'La interfaz sí debe cambiar a esmeralda.');
  });
}

Color _color(WidgetTester tester, String key) =>
    tester.widget<ColoredBox>(find.byKey(ValueKey(key))).color;

int _rojo(Color color) => (color.toARGB32() >> 16) & 0xFF;
int _verde(Color color) => (color.toARGB32() >> 8) & 0xFF;
int _azul(Color color) => color.toARGB32() & 0xFF;

double _distancia(Color a, Color b) {
  final dr = _rojo(a) - _rojo(b);
  final dg = _verde(a) - _verde(b);
  final db = _azul(a) - _azul(b);
  return (dr.abs() + dg.abs() + db.abs()).toDouble();
}

double _contraste(Color a, Color b) {
  final claro = a.computeLuminance();
  final oscuro = b.computeLuminance();
  final mayor = claro > oscuro ? claro : oscuro;
  final menor = claro > oscuro ? oscuro : claro;
  return (mayor + 0.05) / (menor + 0.05);
}
