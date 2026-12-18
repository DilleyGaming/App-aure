import 'package:flutter_application_1/fondo_avisos.dart';
import 'package:flutter_application_1/notificacion_evento.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('deduplicación de aure_aviso', () {
    test('app y vigía calculan el mismo ID para el mismo evento', () {
      final foreground = idNotificacionAureAviso(
        'Spotify',
        'No he podido dirigir Spotify a la tele.',
        grupo: 'Dani',
      );
      final background = idNotificacionAureAviso(
        'Spotify',
        'No he podido dirigir Spotify a la tele.',
        grupo: 'Dani',
      );

      expect(foreground, background);
      expect(foreground, inInclusiveRange(0x40000000, 0x7fffffff));
    });

    test('cambiar contenido o grupo produce otro ID', () {
      final base = idNotificacionAureAviso('Spotify', 'Fallo', grupo: 'Dani');
      expect(
        idNotificacionAureAviso('Spotify', 'Otro fallo', grupo: 'Dani'),
        isNot(base),
      );
      expect(
        idNotificacionAureAviso('Spotify', 'Fallo', grupo: 'Alfonso'),
        isNot(base),
      );
    });

    test('el vigía cede a la app visible y conserva el fallback cerrada', () {
      expect(
        vigiaDebeNotificarSistema('aure_aviso', appVisible: true),
        isFalse,
      );
      expect(
        vigiaDebeNotificarSistema('aure_aviso', appVisible: false),
        isTrue,
      );
    });
  });
}
