import 'dart:convert';

import 'package:flutter_application_1/ha/inventario_fisico.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('construye una identidad fisica estable desde el registro', () {
    final inventario = construirInventarioFisico(
      dispositivos: const [
        RegistroDispositivo(id: 'device-real', nombre: 'Luz privada', areaId: 'area-real'),
      ],
      entidades: const [
        RegistroEntidad(entityId: 'light.luz_privada', deviceId: 'device-real', plataforma: 'hue'),
      ],
      estados: const {
        'light.luz_privada': EstadoInventario(
          entityId: 'light.luz_privada',
          estado: 'on',
          nombre: 'Nombre privado',
        ),
      },
    );

    expect(inventario, hasLength(1));
    expect(inventario.single.claveSesion, 'device:device-real');
    expect(inventario.single.controlEntityIds, ['light.luz_privada']);
    expect(inventario.single.disponible, isTrue);
  });

  test('no pierde entidades cuando falta su dispositivo en el registro', () {
    final inventario = construirInventarioFisico(
      dispositivos: const [],
      entidades: const [
        RegistroEntidad(entityId: 'switch.huerfano', deviceId: 'device-ausente', plataforma: 'test'),
      ],
      estados: const {
        'switch.huerfano': EstadoInventario(entityId: 'switch.huerfano', estado: 'off'),
      },
    );

    expect(inventario, hasLength(1));
    expect(inventario.single.origen, OrigenDispositivoFisico.entidadSinDispositivo);
    expect(inventario.single.entityIds, ['switch.huerfano']);
  });

  test('agrupa endpoints inequivocos de una television fisica', () {
    final inventario = construirInventarioFisico(
      dispositivos: const [
        RegistroDispositivo(
          id: 'sony-device',
          nombre: 'SONY KD-43XH8596',
          fabricante: 'Sony',
          modelo: 'KD-43XH8596',
          areaId: 'salon',
        ),
        RegistroDispositivo(id: 'cast-device', nombre: 'Música en la tele', areaId: 'salon'),
      ],
      entidades: const [
        RegistroEntidad(
          entityId: 'media_player.sony',
          deviceId: 'sony-device',
          plataforma: 'braviatv',
        ),
        RegistroEntidad(
          entityId: 'media_player.cast',
          deviceId: 'cast-device',
          plataforma: 'cast',
        ),
      ],
      estados: const {
        'media_player.sony': EstadoInventario(
          entityId: 'media_player.sony',
          estado: 'on',
          nombre: 'SONY KD-43XH8596',
          claseDispositivo: 'tv',
        ),
        'media_player.cast': EstadoInventario(
          entityId: 'media_player.cast',
          estado: 'idle',
          nombre: 'Música en la tele',
        ),
      },
    );

    expect(inventario, hasLength(1));
    expect(inventario.single.origen, OrigenDispositivoFisico.televisionAgrupada);
    expect(inventario.single.entityIds, containsAll(['media_player.sony', 'media_player.cast']));
  });

  test('el diagnostico no filtra nombres, ids, areas, fabricante ni modelo', () {
    const secretos = [
      'SECRET_DEVICE_ID',
      'SECRET_ENTITY_ID',
      'SECRET_AREA_ID',
      'SECRET_DEVICE_NAME',
      'SECRET_USER_NAME',
      'SECRET_FRIENDLY_NAME',
      'SECRET_MANUFACTURER',
      'SECRET_MODEL_SERIAL',
    ];
    final dispositivos = [
      const RegistroDispositivo(
        id: 'SECRET_DEVICE_ID',
        nombre: 'SECRET_DEVICE_NAME',
        nombreUsuario: 'SECRET_USER_NAME',
        areaId: 'SECRET_AREA_ID',
        fabricante: 'SECRET_MANUFACTURER',
        modelo: 'SECRET_MODEL_SERIAL',
      ),
    ];
    final entidades = [
      const RegistroEntidad(
        entityId: 'light.SECRET_ENTITY_ID',
        deviceId: 'SECRET_DEVICE_ID',
        plataforma: 'hue',
      ),
    ];
    const estados = {
      'light.SECRET_ENTITY_ID': EstadoInventario(
        entityId: 'light.SECRET_ENTITY_ID',
        estado: 'on',
        nombre: 'SECRET_FRIENDLY_NAME',
      ),
    };
    final inventario = construirInventarioFisico(
      dispositivos: dispositivos,
      entidades: entidades,
      estados: estados,
    );
    final diagnostico = crearDiagnosticoSanitizado(
      inventario: inventario,
      entidades: {for (final e in entidades) e.entityId: e},
      estados: estados,
      areas: 1,
      estadoConexion: EstadoConexionDiagnostico.connected,
      usandoFuera: false,
      registrosListos: true,
      generado: DateTime.utc(2026, 12, 15),
    );
    final json = jsonEncode(diagnostico);

    for (final secreto in secretos) {
      expect(json, isNot(contains(secreto)), reason: secreto);
    }
    expect(json, contains('"schema":"aure-diagnostic/1"'));
    expect(json, contains('"status":"connected"'));
  });
}
