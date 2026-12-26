import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../ha/ha_home.dart';
import 'vivienda.dart';

/// Las habitaciones dibujadas de una casa, en un solo archivo que vive en su Home Assistant.
///
/// Es una foto JPEG normal (la portada) con lo demás añadido detrás:
/// `portada | imágenes | índice JSON | largo del índice | largo de las imágenes | "AURECASA"`.
/// Se guarda en Medios como `aure-casa.jpg`, así que solo la ve quien tiene acceso a la casa,
/// y la app publicada no lleva dentro la casa de nadie. Se hace con `tool/paquete_casa.py`.
class PaqueteCasa {
  PaqueteCasa._(this.vivienda, this.imagenes, this.huella);

  static const archivo = 'aure-casa.jpg';
  static const _maximo = 20 * 1024 * 1024;

  final Vivienda vivienda;
  final Map<String, Uint8List> imagenes;
  final String huella;

  /// Lee un paquete; null si el archivo no lo es o está dañado.
  static PaqueteCasa? leer(Uint8List b) {
    try {
      if (b.length < 32 || b.length > _maximo) return null;
      if (ascii.decode(b.sublist(b.length - 8), allowInvalid: true) != 'AURECASA') return null;
      final datos = ByteData.sublistView(b);
      final largoIndice = datos.getUint32(b.length - 16, Endian.little);
      final largoImagenes = datos.getUint32(b.length - 12, Endian.little);
      final indiceEn = b.length - 16 - largoIndice;
      final imagenesEn = indiceEn - largoImagenes;
      if (imagenesEn < 0) return null;
      final indice = jsonDecode(utf8.decode(b.sublist(indiceEn, indiceEn + largoIndice))) as Map<String, dynamic>;
      if (indice['formato'] != 1) return null;
      // Cada versión lleva su huella en el nombre de las imágenes: nunca se mezcla con la anterior.
      final huella = _huella(b);
      final casa = indice['casa'] as Map<String, dynamic>;
      for (final e in casa['estancias'] as List) {
        for (final c in (e as Map)['capas'] as List) {
          (c as Map)['img'] = '$huella/${c['img']}';
          if (c['tapada'] != null) c['tapada'] = '$huella/${c['tapada']}';
        }
      }
      final imagenes = <String, Uint8List>{};
      (indice['imagenes'] as Map<String, dynamic>).forEach((nombre, sitio) {
        final desde = imagenesEn + ((sitio as List)[0] as num).toInt();
        final largo = (sitio[1] as num).toInt();
        if (desde < imagenesEn || largo < 0 || desde + largo > indiceEn) throw const FormatException('imagen fuera de sitio');
        imagenes['$huella/$nombre'] = Uint8List.sublistView(b, desde, desde + largo);
      });
      final vivienda = Vivienda.de(casa);
      for (final e in vivienda.estancias) {
        if (e.capas.isEmpty || e.capas.any((c) => !imagenes.containsKey(c.img) || (c.tapada != null && !imagenes.containsKey(c.tapada)))) return null;
      }
      return vivienda.estancias.isEmpty ? null : PaqueteCasa._(vivienda, imagenes, huella);
    } catch (e) {
      debugPrint('Paquete de casa no válido: $e');
      return null;
    }
  }

  static String _huella(List<int> b) {
    var h = 0x811c9dc5;
    for (final x in b) {
      h = ((h ^ x) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  // ---------- Copia en este aparato ----------

  static File _copia(HaHome home) =>
      File('${Directory.systemTemp.path}/aure_casas/${_huella(utf8.encode(home.direcciones.first))}.jpg');
  static File _fecha(HaHome home) => File('${_copia(home).path}.fecha');

  static PaqueteCasa? guardado(HaHome home) {
    try {
      final f = _copia(home);
      return f.existsSync() ? leer(f.readAsBytesSync()) : null;
    } catch (_) {
      return null;
    }
  }

  static void olvidar(HaHome home) {
    for (final f in [_copia(home), _fecha(home)]) {
      try {
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  /// Pide a la casa su paquete: el nuevo si ha cambiado, o [quitar] si ya no lo tiene.
  static Future<({bool quitar, PaqueteCasa? nuevo})> traer(HaHome home) async {
    const nada = (quitar: false, nuevo: null);
    String? desde;
    try {
      if (_copia(home).existsSync() && _fecha(home).existsSync()) desde = _fecha(home).readAsStringSync();
    } catch (_) {}
    final res = await home.traerMedio(archivo, siCambiaDesde: desde);
    if (res == null || res.statusCode == 304) return nada;
    // La casa ya no lo tiene: se vuelve a la vista de siempre.
    if (res.statusCode == 404) {
      olvidar(home);
      return (quitar: true, nuevo: null);
    }
    if (res.statusCode != 200) return nada;
    final paquete = leer(res.bodyBytes);
    if (paquete == null) return nada;
    try {
      final f = _copia(home)..parent.createSync(recursive: true);
      f.writeAsBytesSync(res.bodyBytes, flush: true);
      final fecha = res.headers['last-modified'];
      if (fecha != null) _fecha(home).writeAsStringSync(fecha);
    } catch (e) {
      debugPrint('No se guarda la casa: $e');
    }
    return (quitar: false, nuevo: paquete);
  }
}
