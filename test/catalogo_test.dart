import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/conecta/catalogo.dart';

void main() {
  group('normalizarBusqueda', () {
    test('ignora tildes, mayúsculas y separadores', () {
      expect(normalizarBusqueda('  CÓDIGO---Mátter  '), 'codigo matter');
      expect(normalizarBusqueda('Televisión'), 'television');
    });
  });

  group('buscarConectores', () {
    test('encuentra por nombre exacto', () {
      final resultados = buscarConectores('Spotify');
      expect(resultados.first.id, 'spotify');
    });

    test('encuentra por intención y alias en distintos alfabetos', () {
      expect(buscarConectores('robot aspirador').first.id, 'roborock');
      expect(buscarConectores('peliculas').first.id, 'netflix');
      expect(buscarConectores('código matter').first.id, 'matter');
      expect(buscarConectores('موسيقى').first.id, 'spotify');
      expect(buscarConectores('музыка').first.id, 'spotify');
      expect(buscarConectores('कैलेंडर').first.id, 'google-calendar');
    });

    test('combina búsqueda y categoría', () {
      final resultados = buscarConectores('musica', categoria: CategoriaConecta.musica);
      expect(resultados, isNotEmpty);
      expect(resultados.every((c) => c.categoria == CategoriaConecta.musica), isTrue);
    });

    test('devuelve una lista vacía para algo desconocido', () {
      expect(buscarConectores('marca totalmente desconocida 9482'), isEmpty);
    });

    test('sin consulta prioriza lo disponible sin ocultar el futuro', () {
      final resultados = buscarConectores('');
      expect(resultados, hasLength(catalogoAure.length));
      expect(resultados.first.etapa, EtapaConector.disponible);
      expect(resultados.any((c) => c.etapa == EtapaConector.proximamente), isTrue);
    });

    test('los identificadores del catálogo son únicos', () {
      final ids = catalogoAure.map((c) => c.id).toSet();
      expect(ids, hasLength(catalogoAure.length));
    });
  });
}
