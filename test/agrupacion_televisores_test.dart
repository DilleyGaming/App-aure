import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/ha/agrupacion_televisores.dart';

EndpointTele endpoint(
  String id,
  String nombre, {
  String? dispositivo,
  String? area = 'salon',
  String? plataforma,
  String? clase = 'tv',
  String? fabricante,
  String? modelo,
  String estado = 'idle',
}) =>
    EndpointTele(
      entityId: id,
      nombre: nombre,
      dispositivoId: dispositivo,
      areaId: area,
      plataforma: plataforma,
      claseDispositivo: clase,
      fabricante: fabricante,
      modelo: modelo,
      estado: estado,
    );

void main() {
  group('agruparTelevisores', () {
    test('une los endpoints Sony, Android TV, Cast y música de una sola tele', () {
      final grupos = agruparTelevisores([
        endpoint(
          'media_player.sony_kd_43xh8596',
          'SONY KD-43XH8596',
          dispositivo: 'sony',
          plataforma: 'braviatv',
          fabricante: 'Sony',
          modelo: 'KD-43XH8596',
        ),
        endpoint(
          'media_player.television',
          'Televisión',
          dispositivo: 'android',
          plataforma: 'androidtv',
        ),
        endpoint(
          'media_player.television_cast',
          'Televisión (Cast)',
          dispositivo: 'cast',
          plataforma: 'cast',
          estado: 'playing',
        ),
        endpoint(
          'media_player.musica_en_la_tele',
          'Música en la tele',
          dispositivo: 'musica',
          plataforma: 'universal',
          clase: null,
        ),
      ]);

      expect(grupos, hasLength(1));
      expect(grupos.single.endpoints, hasLength(4));
      expect(grupos.single.nombre, 'Televisión');
      expect(grupos.single.principal.entityId, 'media_player.television_cast');
    });

    test('no mezcla dos televisores físicos diferentes en la misma habitación', () {
      final grupos = agruparTelevisores([
        endpoint(
          'media_player.sony_a',
          'Sony salón',
          dispositivo: 'sony-a',
          plataforma: 'braviatv',
          fabricante: 'Sony',
          modelo: 'KD-43XH8596',
        ),
        endpoint(
          'media_player.samsung_b',
          'Samsung pared',
          dispositivo: 'samsung-b',
          plataforma: 'samsungtv',
          fabricante: 'Samsung',
          modelo: 'QE55S95',
        ),
      ]);

      expect(grupos, hasLength(2));
      expect(grupos.map((g) => g.endpoints.single.entityId),
          containsAll(['media_player.sony_a', 'media_player.samsung_b']));
    });

    test('une entidades que Home Assistant asocia al mismo dispositivo', () {
      final grupos = agruparTelevisores([
        endpoint('media_player.tv', 'Televisión', dispositivo: 'fisica-1'),
        endpoint('media_player.tv_cast', 'Televisión (Cast)', dispositivo: 'fisica-1', plataforma: 'cast'),
      ]);

      expect(grupos, hasLength(1));
      expect(grupos.single.endpoints, hasLength(2));
    });

    test('mantiene separados reproductores que no son televisores', () {
      final grupos = agruparTelevisores([
        endpoint('media_player.sonos_cocina', 'Sonos cocina', dispositivo: 'sonos', area: 'cocina', clase: 'speaker'),
        endpoint('media_player.sonos_salon', 'Sonos salón', dispositivo: 'sonos-2', clase: 'speaker'),
      ]);

      expect(grupos, isEmpty);
    });

    test('no une televisores sin habitación solo porque tengan el mismo nombre', () {
      final grupos = agruparTelevisores([
        endpoint('media_player.tv_1', 'Televisión', dispositivo: 'tv-1', area: null),
        endpoint('media_player.tv_2', 'Televisión', dispositivo: 'tv-2', area: null),
      ]);

      expect(grupos, hasLength(2));
    });

    test('une la tele identificable y sus endpoints cuando todos están en Otros dispositivos', () {
      final grupos = agruparTelevisores(
        [
          endpoint('media_player.musica_en_la_tele', 'Música en la tele', dispositivo: 'musica', area: null, plataforma: 'universal', clase: null, estado: 'playing'),
          endpoint('media_player.sony_kd_43xh8596', 'SONY KD-43XH8596', dispositivo: 'sony', area: null, plataforma: null, fabricante: null, modelo: null),
          endpoint('media_player.television', 'Televisión', dispositivo: 'android', area: null),
          endpoint('media_player.television_2', 'Televisión', dispositivo: 'cast', area: null, plataforma: 'cast', estado: 'playing'),
        ],
        relacionSinAreaId: 'media_player.television',
      );

      expect(grupos, hasLength(1));
      expect(grupos.single.endpoints, hasLength(4));
      expect(grupos.single.nombre, 'Televisión');
    });

    test('une el caso real sin áreas: Android TV, Cast y dos endpoints de Music Assistant', () {
      final grupos = agruparTelevisores(
        [
          endpoint(
            'media_player.musica_en_la_tele',
            'Música en la tele',
            dispositivo: 'music-track',
            area: null,
            plataforma: 'music_assistant',
            clase: 'speaker',
            estado: 'playing',
          ),
          endpoint(
            'media_player.tv_2',
            'TV',
            dispositivo: 'music-tv',
            area: null,
            plataforma: 'music_assistant',
            clase: 'speaker',
          ),
          endpoint(
            'media_player.television',
            'Televisión',
            dispositivo: 'android-tv',
            area: null,
            plataforma: 'androidtv_remote',
            clase: 'tv',
          ),
          endpoint(
            'media_player.television_cast',
            'Televisión (Cast)',
            dispositivo: 'cast-tv',
            area: null,
            plataforma: 'cast',
          ),
        ],
        relacionSinAreaId: 'media_player.television',
      );

      expect(grupos, hasLength(1));
      expect(grupos.single.endpoints, hasLength(4));
      expect(grupos.single.nombre, 'Televisión');
      expect(grupos.single.principal.entityId, 'media_player.musica_en_la_tele');
    });

    test('no une dos modelos identificables aunque estén en Otros dispositivos', () {
      final grupos = agruparTelevisores(
        [
          endpoint('media_player.sony_kd_43xh8596', 'SONY KD-43XH8596', dispositivo: 'sony', area: null, plataforma: null, fabricante: null, modelo: null),
          endpoint('media_player.samsung_qe55s95', 'SAMSUNG QE55S95', dispositivo: 'samsung', area: null, plataforma: null, fabricante: null, modelo: null),
          endpoint('media_player.television', 'Televisión', dispositivo: 'android', area: null),
        ],
        relacionSinAreaId: 'media_player.sony_kd_43xh8596',
      );

      expect(grupos, hasLength(3));
    });

    test('no une dos endpoints físicos genéricos sin habitación', () {
      final grupos = agruparTelevisores(
        [
          endpoint('media_player.sony_kd_43xh8596', 'SONY KD-43XH8596', dispositivo: 'sony', area: null, plataforma: null, fabricante: null, modelo: null),
          endpoint('media_player.television_1', 'Televisión', dispositivo: 'tv-1', area: null),
          endpoint('media_player.television_2', 'Televisión', dispositivo: 'tv-2', area: null),
        ],
        relacionSinAreaId: 'media_player.sony_kd_43xh8596',
      );

      expect(grupos, hasLength(3));
    });

    test('no confunde un altavoz alfanumérico con una televisión', () {
      final grupos = agruparTelevisores([
        endpoint('media_player.jbl_bar500', 'JBL BAR500', area: null, clase: null),
        endpoint('media_player.sony_ht_a5000', 'SONY HT-A5000', area: null, clase: null),
        endpoint('media_player.samsung_hw_q990d', 'SAMSUNG HW-Q990D', area: null, clase: null),
      ]);

      expect(grupos, isEmpty);
    });

    test('no une dos televisores físicos con el mismo nombre en una estancia', () {
      final grupos = agruparTelevisores([
        endpoint('media_player.tv_1', 'Televisión', dispositivo: 'tv-1'),
        endpoint('media_player.tv_2', 'Televisión', dispositivo: 'tv-2'),
      ]);

      expect(grupos, hasLength(2));
    });

    test('no une dos unidades físicas del mismo modelo', () {
      final grupos = agruparTelevisores([
        endpoint('media_player.sony_1', 'Sony izquierda', dispositivo: 'tv-1', plataforma: 'braviatv', fabricante: 'Sony', modelo: 'KD-43XH8596'),
        endpoint('media_player.sony_2', 'Sony derecha', dispositivo: 'tv-2', plataforma: 'braviatv', fabricante: 'Sony', modelo: 'KD-43XH8596'),
      ]);

      expect(grupos, hasLength(2));
    });
  });

  group('relacionTeleUnica', () {
    test('acepta varios mandos cuando todos resuelven a la misma tele', () {
      expect(
        relacionTeleUnica(['media_player.television', 'media_player.television']),
        'media_player.television',
      );
    });

    test('rechaza mandos ambiguos o asociados a televisores diferentes', () {
      expect(relacionTeleUnica(['media_player.television', null]), isNull);
      expect(relacionTeleUnica(['media_player.television', 'media_player.dormitorio']), isNull);
      expect(relacionTeleUnica(const []), isNull);
    });
  });
}
