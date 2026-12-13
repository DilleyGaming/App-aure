import 'dart:convert';

import 'ha/ha_home.dart';

/// Arreglos que la app aplica en Home Assistant al actualizarse (solo con usuario
/// administrador). Cada uno deja una marca para no repetirse.
Future<void> migrarCasa(HaHome home) async {
  try {
    await _youtubeEntraEnElVideo(home);
  } catch (_) {}
}

/// "Pon un vídeo de…" / "pon … en YouTube": además de buscar, entra en el primer vídeo.
Future<void> _youtubeEntraEnElVideo(HaHome home) async {
  const marca = '[entra-en-video]';
  final c = await home.leerAutomatizacion('aure_tele_extra');
  if (c == null || (c['description'] ?? '').toString().contains(marca)) return;
  final acciones = c['actions'];
  if (acciones is! List) return;
  var cambiado = false;
  for (final a in acciones) {
    if (a is! Map || a['choose'] is! List) continue;
    for (final rama in a['choose'] as List) {
      if (rama is! Map || !jsonEncode(rama['conditions']).contains('buscar')) continue;
      final seq = rama['sequence'];
      if (seq is! List) continue;
      // El mando de la tele que usa esta misma rama.
      var mando = 'remote.sony_kd_43xh8596';
      for (final paso in seq) {
        if (paso is Map && paso['action'] == 'remote.turn_on') {
          final ent = (paso['target'] as Map?)?['entity_id'];
          if (ent is String) mando = ent;
        }
        if (paso is Map && paso['set_conversation_response'] is String) {
          paso['set_conversation_response'] =
              (paso['set_conversation_response'] as String).replaceFirst('Busco ', "{{ 'Busco' if spotify else 'Pongo' }} ");
        }
      }
      seq.add({
        'if': [
          {'condition': 'template', 'value_template': '{{ not spotify }}'},
        ],
        'then': [
          {'delay': {'seconds': 6}},
          {
            'action': 'remote.send_command',
            'target': {'entity_id': mando},
            'data': {'command': 'DPAD_CENTER'},
            'continue_on_error': true,
          },
        ],
      });
      cambiado = true;
    }
  }
  if (!cambiado) return;
  c['description'] = '${c['description'] ?? ''} $marca'.trim();
  c.remove('id');
  await home.guardarAutomatizacion('aure_tele_extra', c);
}
