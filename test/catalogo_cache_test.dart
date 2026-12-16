import 'dart:convert';

import 'package:flutter_application_1/conecta/catalogo_cache.dart';
import 'package:flutter_application_1/conecta/catalogo.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> catalogoValido({int version = 7}) => {
      'version': version,
      'servicios': [
        {
          'id': 'spotify',
          'nombre': 'Spotify',
          'estado': 'conectado',
          'categoria': 'musica',
          'metodos': ['oauth'],
          'capacidades': ['conecta.cap.musica', 'conecta.cap.cuenta'],
          'aliases': ['Música', 'Spotify Connect'],
        },
      ],
    };

void main() {
  group('ValidadorCatalogoConecta', () {
    test('convierte únicamente datos allowlisted en conectores', () {
      final resultado = ValidadorCatalogoConecta.validar(
        catalogoValido(),
        ahora: DateTime.utc(2026, 12, 16, 10),
      );

      expect(resultado, isNotNull);
      expect(resultado!.version, 7);
      expect(resultado.estados, {'Spotify': 'conectado'});
      expect(resultado.conectores.single.categoria, CategoriaConecta.musica);
      expect(resultado.conectores.single.metodos, [MetodoConecta.oauth]);
      expect(resultado.conectores.single.descripcionClave, 'conecta.item.servicio');
      expect(resultado.origen, OrigenCatalogoConecta.servidor);
    });

    test('exige versión, campos y tipos exactos', () {
      expect(ValidadorCatalogoConecta.validar({'servicios': []}), isNull);
      expect(ValidadorCatalogoConecta.validar({...catalogoValido(), 'version': '7'}), isNull);
      expect(ValidadorCatalogoConecta.validar({...catalogoValido(), 'url': 'https://evil.test'}), isNull);

      final conCampo = catalogoValido();
      (conCampo['servicios'] as List).first['accion'] = 'javascript:alert(1)';
      expect(ValidadorCatalogoConecta.validar(conCampo), isNull);
    });

    test('rechaza URLs, caracteres de marcado y enums fuera de allowlist', () {
      for (final cambio in <String, dynamic>{
        'nombre': 'https://evil.test',
        'estado': 'ejecutar',
        'categoria': 'sistema',
        'metodos': ['webhook'],
        'capacidades': ['conecta.cap.admin'],
      }.entries) {
        final payload = catalogoValido();
        (payload['servicios'] as List).first[cambio.key] = cambio.value;
        expect(ValidadorCatalogoConecta.validar(payload), isNull, reason: cambio.key);
      }
      final marcado = catalogoValido();
      (marcado['servicios'] as List).first['nombre'] = '<script>alert(1)</script>';
      expect(ValidadorCatalogoConecta.validar(marcado), isNull);
    });

    test('aplica máximos y rechaza ids duplicados sin aceptar parcialmente', () {
      final demasiados = catalogoValido();
      demasiados['servicios'] = List.generate(
        ValidadorCatalogoConecta.maxServicios + 1,
        (i) => {
          ...((catalogoValido()['servicios'] as List).first as Map<String, dynamic>),
          'id': 'servicio-$i',
        },
      );
      expect(ValidadorCatalogoConecta.validar(demasiados), isNull);

      final duplicado = catalogoValido();
      final serviciosDuplicados = List<dynamic>.from(duplicado['servicios'] as List);
      serviciosDuplicados.add(Map<String, dynamic>.from(serviciosDuplicados.first as Map));
      duplicado['servicios'] = serviciosDuplicados;
      expect(ValidadorCatalogoConecta.validar(duplicado), isNull);
    });
  });

  group('CatalogoConectaStore', () {
    test('persiste y recupera last-known-good por casa y persona', () async {
      final memoria = _AlmacenMemoria();
      final store = CatalogoConectaStore(almacen: memoria);
      final fecha = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
      final validado = ValidadorCatalogoConecta.validar(catalogoValido(), ahora: fecha)!;

      await store.guardar(casa: 'https://casa.local:8123', persona: 'Ana', catalogo: validado);
      final recuperado = await store.leer(casa: 'https://casa.local:8123', persona: 'Ana');

      expect(recuperado, isNotNull);
      expect(recuperado!.version, 7);
      expect(recuperado.guardadoEn, fecha);
      expect(recuperado.origen, OrigenCatalogoConecta.guardado);
      expect(await store.leer(casa: 'https://otra.local', persona: 'Ana'), isNull);
      expect(await store.leer(casa: 'https://casa.local:8123', persona: 'Luis'), isNull);
    });

    test('ignora caché manipulada y conserva separación de claves', () async {
      final memoria = _AlmacenMemoria();
      final store = CatalogoConectaStore(almacen: memoria);
      expect(
        CatalogoConectaStore.clavePara(casa: 'casa-a', persona: 'Ana'),
        isNot(CatalogoConectaStore.clavePara(casa: 'casa-b', persona: 'Ana')),
      );
      memoria.datos[CatalogoConectaStore.clavePara(casa: 'casa-a', persona: 'Ana')] = jsonEncode({
        'schema': 1,
        'guardadoEn': DateTime.now().toUtc().subtract(const Duration(minutes: 1)).toIso8601String(),
        'catalogo': {...catalogoValido(), 'script': 'rm -rf /'},
      });
      expect(await store.leer(casa: 'casa-a', persona: 'Ana'), isNull);
    });
  });
}

class _AlmacenMemoria implements AlmacenCatalogoConecta {
  final datos = <String, String>{};

  @override
  Future<String?> leer(String clave) async => datos[clave];

  @override
  Future<void> escribir(String clave, String valor) async => datos[clave] = valor;
}
