import 'dart:async';

import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../screens/scenes.dart';
import 'mandos.dart';
import 'plantas.dart';
import 'tele.dart';
import 'vivienda.dart';

/// El agua en turquesa y el exterior en cálido; dentro, las luces no se tocan.
Future<void> _piscina(HaHome h, Vivienda v) async {
  final agua = <String>[], fuera = <String>[], fuego = <String>[];
  for (final e in v.estancias.where((e) => e.planta == 'exterior')) {
    for (final c in e.mandos) {
      if (!h.entities.containsKey(c.entidad)) continue;
      if (c.tipo == TipoCapa.fuego) fuego.add(c.entidad!);
      if (c.tipo == TipoCapa.luz) (c.agua ? agua : fuera).add(c.entidad!);
    }
  }
  await Future.wait([
    if (agua.isNotEmpty) h.service('light', 'turn_on', {'entity_id': agua, 'brightness_pct': 90, 'hs_color': [184, 78]}),
    if (fuera.isNotEmpty) h.service('light', 'turn_on', {'entity_id': fuera, 'brightness_pct': 45, 'color_temp_kelvin': 2700}),
    if (fuego.isNotEmpty) h.service('switch', 'turn_on', {'entity_id': fuego}),
  ]);
}

/// Todo apagado, cortinas echadas, garaje y portón cerrados y la puerta con llave. Solo cierra: nunca abre nada.
Future<void> _cerrar(HaHome h, Vivienda v) async {
  final tapas = {for (final e in v.estancias) for (final x in e.tapas) if (h.entities.containsKey(x.entidad)) x.entidad};
  final llaves = [for (final e in h.entities.values) if (e.domain == 'lock' && e.state == 'unlocked') e.id];
  await Future.wait([
    apagarEstancias(h, v.estancias),
    if (tapas.isNotEmpty) h.service('cover', 'close_cover', {'entity_id': tapas.toList()}),
    if (llaves.isNotEmpty) h.service('lock', 'lock', {'entity_id': llaves}),
  ]);
}

/// Escenas que nacen de lo que hay dibujado en la casa: si hay tele, "Cine"; si hay aire caliente, "Ducha".
List<EscenaAure> escenasDe(HaHome home) {
  final v = Viviendas.i.para(home);
  if (v == null || home.soloAreas != null) return escenasAure;
  CapaLuz? tele, aire;
  Estancia? conTele;
  for (final e in v.estancias) {
    for (final c in e.capas) {
      if (c.tipo == TipoCapa.tele && tele == null && home.entities.containsKey(c.entidad)) {
        tele = c;
        conTele = e;
      }
      if (c.tipo == TipoCapa.aire && aire == null && home.entities.containsKey(c.entidad)) aire = c;
    }
  }
  return [
    ...escenasAure,
    if (tele != null)
      EscenaAure('esc.cine', 'esc.cineSub', Icons.movie_outlined, (h, p) async {
        final suyas = {for (final l in conTele!.luces) l.entidad!};
        final otras = h.idsOf('light', (e) => e.isOn && !suyas.contains(e.id));
        await Future.wait([
          TeleViva.poner(h, tele!.entidad!, true),
          if (otras.isNotEmpty) h.service('light', 'turn_off', {'entity_id': otras}),
          for (final id in suyas)
            if (h.entities.containsKey(id))
              h.service('light', 'turn_on', {
                'entity_id': id,
                'brightness_pct': 28,
                if ((h.entities[id]!.attributes['supported_color_modes'] as List?)?.any((m) => m == 'hs' || m == 'xy' || m == 'rgb') ?? false)
                  'hs_color': [220, 92],
              }),
        ]);
      }, const {'salon': .25}),
    if (v.grande) ...[
      if (v.estancias.any((e) => e.agua != null))
        EscenaAure('esc.piscina', 'esc.piscinaSub', Icons.pool, (h, p) => _piscina(h, v), const {'porche': .8}),
      EscenaAure('esc.cerrar', 'esc.cerrarSub', Icons.lock_outline, (h, p) => _cerrar(h, v), const {}),
    ],
    if (aire != null)
      EscenaAure('esc.ducha', 'esc.duchaSub', Icons.shower_outlined, (h, p) async {
        await AireCaliente.encenderSin(h, aire!.entidad!);
      }, const {'dorm': .6}),
  ];
}
