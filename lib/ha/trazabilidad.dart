enum ResultadoAccion { pendiente, aceptada, rechazada, sinConfirmacion }

class AccionLocal {
  const AccionLocal({
    required this.id,
    required this.fecha,
    required this.dominio,
    required this.servicio,
    required this.resultado,
    this.entidadId,
    this.codigoRespuesta,
  });

  final int id;
  final DateTime fecha;
  final String dominio;
  final String servicio;
  final String? entidadId;
  final ResultadoAccion resultado;
  final int? codigoRespuesta;

  AccionLocal copiar({ResultadoAccion? resultado, int? codigoRespuesta}) => AccionLocal(
        id: id,
        fecha: fecha,
        dominio: dominio,
        servicio: servicio,
        entidadId: entidadId,
        resultado: resultado ?? this.resultado,
        codigoRespuesta: codigoRespuesta ?? this.codigoRespuesta,
      );
}

String? entidadPrincipal(dynamic valor) {
  if (valor is String && valor.isNotEmpty) return valor;
  if (valor is List && valor.isNotEmpty) return valor.first?.toString();
  return null;
}
