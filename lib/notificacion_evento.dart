import 'dart:convert';

/// Identificador estable compartido por la app y el isolate de fondo.
///
/// Android reemplaza una notificación con el mismo ID en lugar de crear otra.
/// El bit alto se mantiene libre para que el resultado sea un entero positivo
/// válido en Android, separado de los IDs incrementales pequeños de otros avisos.
int idNotificacionAureAviso(
  String titulo,
  String texto, {
  String grupo = '',
}) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode('$titulo\u001f$texto\u001f$grupo')) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return 0x40000000 | (hash & 0x3fffffff);
}
