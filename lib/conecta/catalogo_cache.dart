import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'catalogo.dart';

/// Procedencia del catálogo que se está mostrando.
enum OrigenCatalogoConecta { servidor, guardado }

/// Último catálogo remoto que superó íntegramente la validación.
///
/// No contiene acciones, plantillas, URLs ni código. Los textos descriptivos y
/// los iconos siguen perteneciendo a la aplicación compilada.
class CatalogoConectaValidado {
  const CatalogoConectaValidado({
    required this.version,
    required this.guardadoEn,
    required this.conectores,
    required this.estados,
    required this.payload,
    this.origen = OrigenCatalogoConecta.servidor,
  });

  final int version;
  final DateTime guardadoEn;
  final List<ConectorAure> conectores;
  final Map<String, String> estados;
  final Map<String, dynamic> payload;
  final OrigenCatalogoConecta origen;

  CatalogoConectaValidado comoGuardado(DateTime fecha) => CatalogoConectaValidado(
        version: version,
        guardadoEn: fecha,
        conectores: conectores,
        estados: estados,
        payload: payload,
        origen: OrigenCatalogoConecta.guardado,
      );
}

/// Validador deliberadamente cerrado para el evento `aure_servicios`.
///
/// Cualquier campo desconocido invalida el documento completo: un catálogo
/// parcialmente aceptado no puede convertirse accidentalmente en una vía para
/// introducir URLs, acciones o contenido ejecutable.
class ValidadorCatalogoConecta {
  static const int maxServicios = 100;
  static const int maxAliases = 10;
  static const int maxMetodos = 4;
  static const int maxCapacidades = 8;

  static const _camposRaiz = {'version', 'servicios'};
  static const _camposServicio = {
    'id',
    'nombre',
    'estado',
    'categoria',
    'metodos',
    'capacidades',
    'aliases',
  };
  static const _estados = {'conectado', 'disponible', 'desconectado'};
  static const _capacidades = {
    'conecta.cap.dispositivos',
    'conecta.cap.local',
    'conecta.cap.musica',
    'conecta.cap.cuenta',
    'conecta.cap.luces',
    'conecta.cap.tele',
    'conecta.cap.limpieza',
    'conecta.cap.movilidad',
    'conecta.cap.pedidos',
    'conecta.cap.agenda',
    'conecta.cap.coche',
  };
  static final _id = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$');
  static final _texto = RegExp(
    r"^[\p{L}\p{N}][\p{L}\p{N}\p{M} .,'’&+()_-]*$",
    unicode: true,
  );

  static CatalogoConectaValidado? validar(dynamic raw, {DateTime? ahora}) {
    if (raw is! Map) return null;
    final raiz = _mapaString(raw);
    if (raiz == null || !_soloCampos(raiz, _camposRaiz)) return null;
    final version = raiz['version'];
    final servicios = raiz['servicios'];
    if (version is! int || version < 1 || version > 1000000000) return null;
    if (servicios is! List || servicios.isEmpty || servicios.length > maxServicios) return null;

    final conectores = <ConectorAure>[];
    final estados = <String, String>{};
    final ids = <String>{};
    final payloadServicios = <Map<String, dynamic>>[];
    for (final rawServicio in servicios) {
      if (rawServicio is! Map) return null;
      final servicio = _mapaString(rawServicio);
      if (servicio == null || !_soloCampos(servicio, _camposServicio)) return null;
      if (!const {'id', 'nombre', 'estado', 'categoria', 'metodos', 'capacidades'}
          .every(servicio.containsKey)) return null;

      final id = servicio['id'];
      final nombre = servicio['nombre'];
      final estado = servicio['estado'];
      final categoriaRaw = servicio['categoria'];
      final metodosRaw = servicio['metodos'];
      final capacidadesRaw = servicio['capacidades'];
      final aliasesRaw = servicio['aliases'] ?? const <dynamic>[];
      if (id is! String || !_id.hasMatch(id) || !ids.add(id)) return null;
      if (nombre is! String || !_textoSeguro(nombre, 80)) return null;
      if (estado is! String || !_estados.contains(estado)) return null;
      if (categoriaRaw is! String) return null;
      final categoria = _categoria(categoriaRaw);
      if (categoria == null) return null;
      final metodos = _metodos(metodosRaw);
      if (metodos == null) return null;
      final capacidades = _listaAllowlist(capacidadesRaw, _capacidades, maxCapacidades);
      if (capacidades == null) return null;
      final aliases = _aliases(aliasesRaw);
      if (aliases == null) return null;

      conectores.add(ConectorAure(
        id: id,
        nombre: nombre,
        descripcionClave: 'conecta.item.servicio',
        categoria: categoria,
        metodos: metodos,
        etapa: EtapaConector.disponible,
        aliases: aliases,
        capacidadesClaves: capacidades,
        servicio: nombre,
      ));
      estados[nombre] = estado;
      payloadServicios.add({
        'id': id,
        'nombre': nombre,
        'estado': estado,
        'categoria': categoriaRaw,
        'metodos': [for (final metodo in metodos) _metodoJson(metodo)],
        'capacidades': capacidades,
        if (aliases.isNotEmpty) 'aliases': aliases,
      });
    }

    final fecha = (ahora ?? DateTime.now()).toUtc();
    final payload = <String, dynamic>{
      'version': version,
      'servicios': List<Map<String, dynamic>>.unmodifiable(
        payloadServicios.map((item) => Map<String, dynamic>.unmodifiable(item)),
      ),
    };
    return CatalogoConectaValidado(
      version: version,
      guardadoEn: fecha,
      conectores: List.unmodifiable(conectores),
      estados: Map.unmodifiable(estados),
      payload: Map.unmodifiable(payload),
    );
  }

  static Map<String, dynamic>? _mapaString(Map raw) {
    if (raw.keys.any((key) => key is! String)) return null;
    return Map<String, dynamic>.from(raw);
  }

  static bool _soloCampos(Map<String, dynamic> mapa, Set<String> permitidos) =>
      mapa.keys.every(permitidos.contains);

  static bool _textoSeguro(String valor, int maximo) {
    if (valor.isEmpty || valor.length > maximo || valor.trim() != valor) return false;
    if (!_texto.hasMatch(valor)) return false;
    final minusculas = valor.toLowerCase();
    return !minusculas.contains('://') &&
        !minusculas.contains('javascript:') &&
        !minusculas.contains('data:') &&
        !minusculas.contains('<script') &&
        !minusculas.contains('onerror');
  }

  static CategoriaConecta? _categoria(String valor) {
    for (final categoria in CategoriaConecta.values) {
      if (categoria.name == valor) return categoria;
    }
    return null;
  }

  static List<MetodoConecta>? _metodos(dynamic raw) {
    if (raw is! List || raw.isEmpty || raw.length > maxMetodos) return null;
    final resultado = <MetodoConecta>[];
    for (final valor in raw) {
      if (valor is! String) return null;
      final metodo = switch (valor) {
        'home_assistant' => MetodoConecta.homeAssistant,
        'matter' => MetodoConecta.matter,
        'qr' => MetodoConecta.qr,
        'oauth' => MetodoConecta.oauth,
        'red_local' => MetodoConecta.redLocal,
        'bluetooth' => MetodoConecta.bluetooth,
        _ => null,
      };
      if (metodo == null || resultado.contains(metodo)) return null;
      resultado.add(metodo);
    }
    return List.unmodifiable(resultado);
  }

  static String _metodoJson(MetodoConecta metodo) => switch (metodo) {
        MetodoConecta.homeAssistant => 'home_assistant',
        MetodoConecta.matter => 'matter',
        MetodoConecta.qr => 'qr',
        MetodoConecta.oauth => 'oauth',
        MetodoConecta.redLocal => 'red_local',
        MetodoConecta.bluetooth => 'bluetooth',
      };

  static List<String>? _listaAllowlist(dynamic raw, Set<String> permitidos, int maximo) {
    if (raw is! List || raw.length > maximo) return null;
    final resultado = <String>[];
    for (final valor in raw) {
      if (valor is! String || !permitidos.contains(valor) || resultado.contains(valor)) return null;
      resultado.add(valor);
    }
    return List.unmodifiable(resultado);
  }

  static List<String>? _aliases(dynamic raw) {
    if (raw is! List || raw.length > maxAliases) return null;
    final resultado = <String>[];
    for (final valor in raw) {
      if (valor is! String || !_textoSeguro(valor, 60) || resultado.contains(valor)) return null;
      resultado.add(valor);
    }
    return List.unmodifiable(resultado);
  }
}

abstract class AlmacenCatalogoConecta {
  Future<String?> leer(String clave);
  Future<void> escribir(String clave, String valor);
}

class AlmacenCatalogoConectaSeguro implements AlmacenCatalogoConecta {
  AlmacenCatalogoConectaSeguro({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> leer(String clave) => _storage.read(key: clave);

  @override
  Future<void> escribir(String clave, String valor) => _storage.write(key: clave, value: valor);
}

/// Caché persistente last-known-good, aislada por casa y persona.
class CatalogoConectaStore {
  CatalogoConectaStore({AlmacenCatalogoConecta? almacen})
      : _almacen = almacen ?? AlmacenCatalogoConectaSeguro();

  static const _prefijo = 'aure_catalogo_conecta_lkg_v1_';
  final AlmacenCatalogoConecta _almacen;

  static String clavePara({required String casa, required String persona}) {
    final identidad = utf8.encode('${casa.trim()}\u0000${persona.trim().toLowerCase()}');
    return '$_prefijo${base64Url.encode(identidad).replaceAll('=', '')}';
  }

  Future<void> guardar({
    required String casa,
    required String persona,
    required CatalogoConectaValidado catalogo,
  }) async {
    if (casa.trim().isEmpty || persona.trim().isEmpty) return;
    // No confiamos ni siquiera en instancias construidas por otro llamador:
    // antes de persistir, el payload vuelve a atravesar la misma frontera.
    final seguro = ValidadorCatalogoConecta.validar(
      catalogo.payload,
      ahora: catalogo.guardadoEn,
    );
    if (seguro == null) throw const FormatException('catálogo no válido');
    final envoltorio = {
      'schema': 1,
      'guardadoEn': seguro.guardadoEn.toUtc().toIso8601String(),
      'catalogo': seguro.payload,
    };
    await _almacen.escribir(
      clavePara(casa: casa, persona: persona),
      jsonEncode(envoltorio),
    );
  }

  Future<CatalogoConectaValidado?> leer({required String casa, required String persona}) async {
    if (casa.trim().isEmpty || persona.trim().isEmpty) return null;
    try {
      final raw = await _almacen.leer(clavePara(casa: casa, persona: persona));
      if (raw == null || raw.length > 100000) return null;
      final envoltorio = jsonDecode(raw);
      if (envoltorio is! Map || envoltorio.length != 3 || envoltorio['schema'] != 1) return null;
      final fechaRaw = envoltorio['guardadoEn'];
      if (fechaRaw is! String) return null;
      final fecha = DateTime.tryParse(fechaRaw)?.toUtc();
      if (fecha == null || fecha.isAfter(DateTime.now().toUtc().add(const Duration(minutes: 5)))) return null;
      final validado = ValidadorCatalogoConecta.validar(envoltorio['catalogo'], ahora: fecha);
      return validado?.comoGuardado(fecha);
    } catch (_) {
      return null;
    }
  }
}
