import 'agrupacion_televisores.dart';

class RegistroDispositivo {
  const RegistroDispositivo({
    required this.id,
    this.nombre,
    this.nombreUsuario,
    this.areaId,
    this.fabricante,
    this.modelo,
  });

  final String id;
  final String? nombre;
  final String? nombreUsuario;
  final String? areaId;
  final String? fabricante;
  final String? modelo;

  factory RegistroDispositivo.desde(Map<dynamic, dynamic> datos) => RegistroDispositivo(
        id: (datos['id'] ?? '').toString(),
        nombre: _texto(datos['name']),
        nombreUsuario: _texto(datos['name_by_user']),
        areaId: _texto(datos['area_id']),
        fabricante: _texto(datos['manufacturer']),
        modelo: _texto(datos['model']),
      );
}

class RegistroEntidad {
  const RegistroEntidad({
    required this.entityId,
    this.deviceId,
    this.areaId,
    this.plataforma,
    this.nombreOriginal,
    this.deshabilitada = false,
    this.oculta = false,
  });

  final String entityId;
  final String? deviceId;
  final String? areaId;
  final String? plataforma;
  final String? nombreOriginal;
  final bool deshabilitada;
  final bool oculta;

  String get dominio => entityId.split('.').first;

  factory RegistroEntidad.desde(Map<dynamic, dynamic> datos) => RegistroEntidad(
        entityId: (datos['entity_id'] ?? '').toString(),
        deviceId: _texto(datos['device_id']),
        areaId: _texto(datos['area_id']),
        plataforma: _texto(datos['platform']),
        nombreOriginal: _texto(datos['original_name']),
        deshabilitada: datos['disabled_by'] != null,
        oculta: datos['hidden_by'] != null,
      );
}

class EstadoInventario {
  const EstadoInventario({
    required this.entityId,
    required this.estado,
    this.nombre,
    this.claseDispositivo,
  });

  final String entityId;
  final String estado;
  final String? nombre;
  final String? claseDispositivo;

  factory EstadoInventario.desde(String entityId, String estado, Map<String, dynamic> atributos) => EstadoInventario(
        entityId: entityId,
        estado: estado,
        nombre: _texto(atributos['friendly_name']),
        claseDispositivo: _texto(atributos['device_class']),
      );
}

enum OrigenDispositivoFisico { registro, televisionAgrupada, entidadSinDispositivo }

enum EstadoConexionDiagnostico { connected, connecting, disconnected, error, unknown }

class DispositivoFisico {
  const DispositivoFisico({
    required this.claveSesion,
    required this.origen,
    required this.nombre,
    required this.deviceIds,
    required this.entityIds,
    required this.controlEntityIds,
    required this.remoteEntityIds,
    required this.disponible,
    required this.ambiguo,
    this.areaId,
    this.fabricante,
    this.modelo,
  });

  final String claveSesion;
  final OrigenDispositivoFisico origen;
  final String nombre;
  final Set<String> deviceIds;
  final List<String> entityIds;
  final List<String> controlEntityIds;
  final List<String> remoteEntityIds;
  final String? areaId;
  final String? fabricante;
  final String? modelo;
  final bool disponible;
  final bool ambiguo;
}

const _dominiosControlables = {'light', 'switch', 'cover', 'climate', 'media_player', 'fan'};
const _dominiosFisicosSinDispositivo = {
  ..._dominiosControlables,
  'lock',
  'alarm_control_panel',
  'camera',
  'remote',
  'vacuum',
  'water_heater',
  'humidifier',
  'lawn_mower',
};

List<DispositivoFisico> construirInventarioFisico({
  required Iterable<RegistroDispositivo> dispositivos,
  required Iterable<RegistroEntidad> entidades,
  required Map<String, EstadoInventario> estados,
  String? relacionTeleSinAreaId,
}) {
  // Home Assistant conserva en el registro entidades deshabilitadas u ocultas
  // que no representan aparatos utilizables. No deben crear tarjetas ni inflar
  // el inventario físico de Auré.
  final entidadesValidas = entidades
      .where((e) => e.entityId.isNotEmpty && !e.deshabilitada && !e.oculta)
      .toList(growable: false);
  final dispositivosConEntidad = entidadesValidas.map((e) => e.deviceId).whereType<String>().toSet();
  final dispositivosPorId = {
    for (final d in dispositivos.where((d) => d.id.isNotEmpty && dispositivosConEntidad.contains(d.id))) d.id: d,
  };
  final entidadesPorId = {for (final e in entidadesValidas) e.entityId: e};
  final claves = <String>{
    ...dispositivosPorId.keys.map((id) => 'device:$id'),
    ...entidadesValidas
        .where((e) => e.deviceId == null || !dispositivosPorId.containsKey(e.deviceId))
        .where((e) => _dominiosFisicosSinDispositivo.contains(e.dominio))
        .map((e) => 'entity:${e.entityId}'),
  }.toList()..sort();
  final indice = {for (final (i, clave) in claves.indexed) clave: i};
  final padre = List<int>.generate(claves.length, (i) => i);

  int raiz(int i) {
    var r = i;
    while (padre[r] != r) {
      padre[r] = padre[padre[r]];
      r = padre[r];
    }
    return r;
  }

  void unir(String a, String b) {
    final ia = indice[a];
    final ib = indice[b];
    if (ia == null || ib == null) return;
    final ra = raiz(ia);
    final rb = raiz(ib);
    if (ra != rb) padre[rb] = ra;
  }

  final endpoints = <EndpointTele>[];
  for (final e in entidadesValidas.where((e) => e.dominio == 'media_player')) {
    final estado = estados[e.entityId];
    final d = e.deviceId == null ? null : dispositivosPorId[e.deviceId];
    endpoints.add(EndpointTele(
      entityId: e.entityId,
      nombre: estado?.nombre ?? e.nombreOriginal ?? e.entityId,
      dispositivoId: e.deviceId,
      areaId: e.areaId ?? d?.areaId,
      plataforma: e.plataforma,
      claseDispositivo: estado?.claseDispositivo,
      fabricante: d?.fabricante,
      modelo: d?.modelo,
      estado: estado?.estado ?? 'unknown',
    ));
  }

  final gruposTele = agruparTelevisores(endpoints, relacionSinAreaId: relacionTeleSinAreaId);
  final nombreGrupoPorEntidad = <String, String>{};
  for (final grupo in gruposTele) {
    final miembros = grupo.endpoints
        .map((e) => e.dispositivoId != null && dispositivosPorId.containsKey(e.dispositivoId)
            ? 'device:${e.dispositivoId}'
            : 'entity:${e.entityId}')
        .toSet()
        .toList();
    for (final miembro in miembros.skip(1)) {
      unir(miembros.first, miembro);
    }
    for (final e in grupo.endpoints) {
      nombreGrupoPorEntidad[e.entityId] = grupo.nombre;
    }
  }

  final grupos = <int, Set<String>>{};
  for (final clave in claves) {
    grupos.putIfAbsent(raiz(indice[clave]!), () => <String>{}).add(clave);
  }

  final resultado = <DispositivoFisico>[];
  for (final clavesGrupo in grupos.values) {
    final clavesOrdenadas = clavesGrupo.toList()..sort();
    final deviceIds = clavesGrupo.where((k) => k.startsWith('device:')).map((k) => k.substring(7)).toSet();
    final entityIds = <String>{
      for (final e in entidadesValidas)
        if ((e.deviceId != null && deviceIds.contains(e.deviceId)) || clavesGrupo.contains('entity:${e.entityId}')) e.entityId,
    }.toList()..sort();
    final registros = deviceIds.map((id) => dispositivosPorId[id]).whereType<RegistroDispositivo>().toList();
    final areas = <String>{
      for (final id in entityIds)
        if ((entidadesPorId[id]?.areaId ??
                (entidadesPorId[id]?.deviceId == null ? null : dispositivosPorId[entidadesPorId[id]!.deviceId]?.areaId)) !=
            null)
          (entidadesPorId[id]?.areaId ?? dispositivosPorId[entidadesPorId[id]!.deviceId]?.areaId)!,
    };
    final nombresTele = entityIds.map((id) => nombreGrupoPorEntidad[id]).whereType<String>().toSet();
    final nombre = nombresTele.length == 1
        ? nombresTele.single
        : registros.map((d) => d.nombreUsuario ?? d.nombre).whereType<String>().firstOrNull ??
            entityIds.map((id) => estados[id]?.nombre ?? entidadesPorId[id]?.nombreOriginal).whereType<String>().firstOrNull ??
            'Dispositivo';
    final fabricante = registros.map((d) => d.fabricante).whereType<String>().toSet();
    final modelo = registros.map((d) => d.modelo).whereType<String>().toSet();
    final control = entityIds.where((id) => _dominiosControlables.contains(id.split('.').first)).toList();
    final remotos = entityIds.where((id) => id.startsWith('remote.')).toList();
    final estadosGrupo = entityIds.map((id) => estados[id]?.estado).whereType<String>().toList();
    final agrupada = nombresTele.isNotEmpty && deviceIds.length > 1;
    resultado.add(DispositivoFisico(
      claveSesion: clavesOrdenadas.join('|'),
      origen: agrupada
          ? OrigenDispositivoFisico.televisionAgrupada
          : (deviceIds.isEmpty ? OrigenDispositivoFisico.entidadSinDispositivo : OrigenDispositivoFisico.registro),
      nombre: nombre,
      deviceIds: Set.unmodifiable(deviceIds),
      entityIds: List.unmodifiable(entityIds),
      controlEntityIds: List.unmodifiable(control),
      remoteEntityIds: List.unmodifiable(remotos),
      areaId: areas.length == 1 ? areas.single : null,
      fabricante: fabricante.length == 1 ? fabricante.single : null,
      modelo: modelo.length == 1 ? modelo.single : null,
      disponible: estadosGrupo.any((s) => s != 'unavailable' && s != 'unknown'),
      ambiguo: areas.length > 1 || fabricante.length > 1 || modelo.length > 1,
    ));
  }
  resultado.sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
  return List.unmodifiable(resultado);
}

Map<String, dynamic> crearDiagnosticoSanitizado({
  required List<DispositivoFisico> inventario,
  required Map<String, RegistroEntidad> entidades,
  required Map<String, EstadoInventario> estados,
  required int areas,
  required EstadoConexionDiagnostico estadoConexion,
  required bool usandoFuera,
  required bool registrosListos,
  DateTime? generado,
}) {
  final dispositivosOrdenados = [...inventario]..sort((a, b) => a.claveSesion.toString().compareTo(b.claveSesion.toString()));
  final areaIds = dispositivosOrdenados.map((d) => d.areaId).whereType<String>().toSet().toList()..sort();
  final areaRefs = {for (final (i, id) in areaIds.indexed) id: 'area_${(i + 1).toString().padLeft(3, '0')}'};
  var contadorEntidad = 0;
  var noDisponibles = 0;
  var huerfanas = 0;
  final aparatos = <Map<String, dynamic>>[];

  for (final (i, d) in dispositivosOrdenados.indexed) {
    if (d.origen == OrigenDispositivoFisico.entidadSinDispositivo) huerfanas += d.entityIds.length;
    final listaEntidades = <Map<String, dynamic>>[];
    for (final id in d.entityIds) {
      final registro = entidades[id];
      final estado = estados[id];
      final disponibilidad = switch (estado?.estado) {
        'unavailable' => 'unavailable',
        'unknown' || null => 'unknown',
        _ => 'available',
      };
      if (disponibilidad != 'available') noDisponibles++;
      contadorEntidad++;
      listaEntidades.add({
        'ref': 'entity_${contadorEntidad.toString().padLeft(3, '0')}',
        'domain': id.split('.').first,
        if (registro?.plataforma != null) 'platform': registro!.plataforma,
        if (estado?.claseDispositivo != null) 'device_class': estado!.claseDispositivo,
        'availability': disponibilidad,
        'control': d.controlEntityIds.contains(id),
        'disabled': registro?.deshabilitada ?? false,
        'hidden': registro?.oculta ?? false,
      });
    }
    aparatos.add({
      'ref': 'device_${(i + 1).toString().padLeft(3, '0')}',
      'origin': d.origen.name,
      if (d.areaId != null) 'area_ref': areaRefs[d.areaId],
      // Fabricante y modelo pueden contener texto libre o números de serie en
      // integraciones de terceros; no salen del móvil en el diagnóstico.
      'available': d.disponible,
      'ambiguous': d.ambiguo,
      'registry_device_count': d.deviceIds.length,
      'entities': listaEntidades,
    });
  }

  return {
    'schema': 'aure-diagnostic/1',
    'generated_at_utc': (generado ?? DateTime.now()).toUtc().toIso8601String(),
    'connection': {
      'status': estadoConexion.name,
      'route': usandoFuera ? 'remote' : 'local',
      'registries_ready': registrosListos,
    },
    'summary': {
      'areas': areas,
      'physical_devices': inventario.length,
      'entities': contadorEntidad,
      'unavailable_entities': noDisponibles,
      'orphan_entities': huerfanas,
      'ambiguous_devices': inventario.where((d) => d.ambiguo).length,
    },
    'areas': [
      for (final ref in areaRefs.values)
        {
          'ref': ref,
          'device_count': aparatos.where((d) => d['area_ref'] == ref).length,
        },
    ],
    'devices': aparatos,
  };
}

String? _texto(dynamic valor) {
  final texto = valor?.toString().trim();
  return texto == null || texto.isEmpty ? null : texto;
}
