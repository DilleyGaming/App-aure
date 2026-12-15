import 'package:flutter_application_1/ha/trazabilidad.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('extrae un objetivo principal sin serializar datos de servicio', () {
    expect(entidadPrincipal('light.salon'), 'light.salon');
    expect(entidadPrincipal(['media_player.tele', 'remote.tele']), 'media_player.tele');
    expect(entidadPrincipal(const <String>[]), isNull);
    expect(entidadPrincipal(null), isNull);
  });

  test('una accion conserva solo metadatos minimos', () {
    final accion = AccionLocal(
      id: 1,
      fecha: DateTime.utc(2026),
      dominio: 'light',
      servicio: 'turn_on',
      entidadId: 'light.salon',
      resultado: ResultadoAccion.pendiente,
    );
    final terminada = accion.copiar(resultado: ResultadoAccion.aceptada, codigoRespuesta: 200);
    expect(terminada.resultado, ResultadoAccion.aceptada);
    expect(terminada.codigoRespuesta, 200);
    expect(terminada.entidadId, 'light.salon');
  });
}
