import 'dart:async';

import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/avisos.dart';
import '../widgets/common.dart';
import 'vivienda.dart';
import 'vivo.dart';

/// Las luces de una estancia, sin repetir.
List<HaEntity> lucesDe(HaHome home, Estancia e) => [
      for (final c in e.luces)
        if (home.entities[c.entidad] != null && home.entities[c.entidad]!.state != 'unavailable') home.entities[c.entidad]!,
    ];

/// Todas las luces de la casa: un grupo cuenta una vez y sus focos no se repiten.
List<HaEntity> lucesDeCasa(HaHome home) {
  final luces = [for (final l in home.lights) if (l.state != 'unavailable') l];
  final dentro = <String>{
    for (final l in luces)
      for (final f in (l.attributes['entity_id'] as List? ?? const [])) f.toString(),
  };
  return [for (final l in luces) if (!dentro.contains(l.id)) l];
}

int encendidasDe(List<HaEntity> luces) => luces.where(Vivo.i.encendida).length;

String cuantasLuces(int n) => n == 0 ? t('luces.ninguna') : (n == 1 ? t('luces.una') : t('luces.varias', {'n': '$n'}));

/// Enciende o apaga muchas luces de una vez, y deja deshacerlo: tocar sin querer no cuesta nada.
Future<void> ponerLuces(BuildContext context, HaHome home, List<HaEntity> luces, bool encender) async {
  final cambian = [for (final l in luces) if (Vivo.i.encendida(l) != encender) l];
  if (cambian.isEmpty) return;
  Tacto.confirmar();
  final antes = {for (final l in cambian) l.id: Vivo.i.nivel(l)};
  final ids = [for (final l in cambian) l.id];
  Avisos.mostrar(
    context,
    encender ? t(ids.length == 1 ? 'luces.encendidaUna' : 'luces.encendidasN', {'n': '${ids.length}'}) : t(ids.length == 1 ? 'luces.apagadaUna' : 'luces.apagadasN', {'n': '${ids.length}'}),
    icono: encender ? Icons.lightbulb : Icons.lightbulb_outline,
    accion: (
      t('luces.deshacer'),
      () {
        if (encender) {
          unawaited(home.service('light', 'turn_off', {'entity_id': ids}));
          return;
        }
        // Cada una vuelve a como estaba.
        final porNivel = <int, List<String>>{};
        antes.forEach((id, v) => porNivel.putIfAbsent((v * 100).round().clamp(1, 100), () => []).add(id));
        for (final x in porNivel.entries) {
          unawaited(home.service('light', 'turn_on', {'entity_id': x.value, 'brightness_pct': x.key}));
        }
      },
    ),
  );
  await home.service('light', encender ? 'turn_on' : 'turn_off', {'entity_id': ids, if (encender) 'brightness_pct': 70});
}

/// Encender o apagar todas: siempre los dos botones, siempre en el mismo orden.
class EncenderApagar extends StatelessWidget {
  const EncenderApagar({super.key, required this.home, required this.luces, this.pequeno = false, this.corto = false});

  final HaHome home;
  final List<HaEntity> Function() luces;
  final bool pequeno;

  /// «Encender» a secas: dentro de una planta ya se entiende cuáles.
  final bool corto;

  @override
  Widget build(BuildContext context) {
    final todas = luces(), n = encendidasDe(todas);
    Widget boton(String texto, IconData icono, bool encender, bool sirve) => Expanded(
          child: Pressable(
            label: texto,
            onTap: sirve ? () => unawaited(ponerLuces(context, home, luces(), encender)) : null,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 220),
              opacity: sirve ? 1 : .42,
              child: Container(
                height: pequeno ? 46 : 58,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: pequeno ? Colors.transparent : AureColors.panelAlto,
                  borderRadius: BorderRadius.circular(pequeno ? 23 : 19),
                  border: Border.all(color: pequeno ? const Color(0x42F4EEE3) : Colors.transparent),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icono, size: pequeno ? 18 : 21, color: AureColors.dorado),
                    const SizedBox(width: 9),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(texto, maxLines: 1, style: sans(pequeno ? 14 : 15.5, weight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    return Row(
      children: [
        boton(t(corto ? 'luces.encenderCorto' : 'luces.encender'), Icons.lightbulb, true, n < todas.length),
        const SizedBox(width: 10),
        boton(t(corto ? 'luces.apagarCorto' : 'luces.apagar'), Icons.lightbulb_outline, false, n > 0),
      ],
    );
  }
}

/// Las luces de toda la casa en una tarjeta, para el inicio de cualquier casa.
class TarjetaLucesCasa extends StatelessWidget {
  const TarjetaLucesCasa({super.key, required this.home});

  final HaHome home;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([home, Vivo.i]),
        builder: (context, _) {
          final luces = lucesDeCasa(home);
          if (luces.length < 2) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${t('luces.casa')}  ·  ${cuantasLuces(encendidasDe(luces))}', textAlign: TextAlign.center, style: sans(14, color: AureColors.gris)),
              const SizedBox(height: 10),
              EncenderApagar(home: home, luces: () => lucesDeCasa(home)),
            ],
          );
        },
      );
}
