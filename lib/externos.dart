import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'ha/ha_home.dart';

/// Servicios de fuera (Uber, Cabify, Glovo, Amazon…). No dejan que otra app pida o compre
/// por ti, así que Auré abre su app con todo preparado (destino, búsqueda) y la persona
/// solo confirma y paga allí. Nada se compra ni se pide sin que lo confirme la persona.
class Externos {
  Externos._();

  static String _limpia(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[¿?¡!.,]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^(aur[eé] |oye |por favor )'), '')
      .replaceAll(RegExp(r' por favor$'), '')
      .trim();

  static Future<bool> _abrir(String url) async {
    try {
      return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// ¿Es una petición para un servicio de fuera (coche, comida, Amazon)?
  static bool corresponde(String frase) {
    final f = _limpia(frase);
    return RegExp(r'\b(uber|cabify|bolt|taxi|glovo|just ?eat|uber ?eats|amazon)\b').hasMatch(f) ||
        RegExp(r'^(?:p[ií]de(?:me)?|ll[aá]ma(?:me)?|necesito) (?:un |una )?coche\b').hasMatch(f);
  }

  /// La IA ha dicho que no puede hacerlo ella: entonces se abre la app como plan B.
  static bool noHaPodido(String respuesta) => RegExp(
          r'no (puedo|tengo acceso|es posible|dispongo|estoy conectad|tengo la capacidad|me es posible)|no he podido|no tengo (forma|manera)|no est[aá] (disponible|conectad)|fuera de mi alcance|no hay (ninguna )?integraci',
          caseSensitive: false)
      .hasMatch(respuesta);

  /// Si la frase es para un servicio de fuera, lo abre y devuelve qué decir; si no, null.
  static Future<String?> intentar(HaHome home, String frase) async {
    final f = _limpia(frase);

    // ---- Coche: Uber, Cabify, Bolt, taxi ----
    final coche = RegExp(
            r'^(?:p[ií]de(?:me)?|ll[aá]ma(?:me)?|quiero|necesito|busca(?:me)?) (?:un |una )?(uber|cabify|bolt|taxi|coche)(?: (?:para (?:ir )?|que me lleve )?(?:a|al|a la|hasta|hasta el|hasta la) (.+))?$')
        .firstMatch(f);
    if (coche != null) {
      final servicio = coche.group(1)!;
      final destino = coche.group(2)?.trim();
      if (servicio == 'cabify') {
        await _abrir('cabify://');
        return destino == null
            ? 'Te abro Cabify. Confirma el viaje en la app.'
            : 'Te abro Cabify; pon como destino $destino y confirma el viaje.';
      }
      if (servicio == 'bolt') {
        await _abrir('https://bolt.eu/');
        return 'Te abro Bolt. Confirma el viaje en la app.';
      }
      // Uber (también para "taxi" o "coche"): con el destino ya puesto.
      var url = 'https://m.uber.com/ul/?action=setPickup&pickup=my_location';
      if (destino != null) {
        final lugar = await _buscarLugar(home, destino);
        if (lugar != null) {
          url += '&dropoff[latitude]=${lugar.$1}&dropoff[longitude]=${lugar.$2}'
              '&dropoff[nickname]=${Uri.encodeQueryComponent(destino)}';
        } else {
          url += '&dropoff[formatted_address]=${Uri.encodeQueryComponent(destino)}';
        }
      }
      await _abrir(url);
      return destino == null
          ? 'Te abro Uber. Elige el destino y confirma el viaje.'
          : 'Te abro Uber con destino $destino. Revisa el precio y confirma el viaje en la app.';
    }

    // ---- Comida: Glovo, Just Eat, Uber Eats ----
    final comida = RegExp(r'(glovo|just eat|justeat|uber eats|ubereats)').firstMatch(f);
    if (comida != null && RegExp(r'^(p[ií]de|p[ií]deme|quiero|abre|pon|busca|b[uú]scame)\b').hasMatch(f)) {
      final app = comida.group(1)!;
      final (url, nombre) = switch (app) {
        'glovo' => ('https://glovoapp.com/', 'Glovo'),
        'just eat' || 'justeat' => ('https://www.just-eat.es/', 'Just Eat'),
        _ => ('https://www.ubereats.com/', 'Uber Eats'),
      };
      await _abrir(url);
      return 'Te abro $nombre. Elige y confirma el pedido allí.';
    }

    // ---- Amazon ----
    final amazon = RegExp(r'^(?:busca|b[uú]scame|compra|c[oó]mprame|p[ií]de(?:me)?|mira) (.+?) en amazon$').firstMatch(f);
    if (amazon != null) {
      final cosa = amazon.group(1)!.replaceAll(RegExp(r'^(un |una |unos |unas |el |la |los |las )'), '');
      await _abrir('https://www.amazon.es/s?k=${Uri.encodeQueryComponent(cosa)}');
      return 'Te abro Amazon con «$cosa». La compra la confirmas tú allí.';
    }
    final aLista = RegExp(r'^(?:a[ñn]ade|apunta|pon) (.+?) (?:a|en) (?:la )?lista de amazon$').firstMatch(f);
    if (aLista != null && home.entities.containsKey('todo.lista_de_la_compra')) {
      final cosa = aLista.group(1)!;
      await home.service('todo', 'add_item', {
        'entity_id': 'todo.lista_de_la_compra',
        'item': '${cosa[0].toUpperCase()}${cosa.substring(1)} (Amazon)',
      });
      return 'Apuntado «$cosa» para Amazon en la lista de la compra.';
    }
    return null;
  }

  /// Coordenadas de un sitio ("el aeropuerto", "la estación del norte"), buscando cerca de casa.
  static Future<(double, double)?> _buscarLugar(HaHome home, String sitio) async {
    try {
      final casa = home.entities['zone.home']?.attributes;
      final lat = (casa?['latitude'] as num?)?.toDouble();
      final lon = (casa?['longitude'] as num?)?.toDouble();
      final cerca = lat != null && lon != null
          ? '&viewbox=${lon - 0.6},${lat + 0.6},${lon + 0.6},${lat - 0.6}&bounded=0'
          : '';
      final consulta = sitio.replaceAll(RegExp(r'^(el |la |los |las )'), '');
      final r = await http.get(
        Uri.parse('https://nominatim.openstreetmap.org/search?format=json&limit=1'
            '&q=${Uri.encodeQueryComponent(consulta)}$cerca'),
        headers: {'User-Agent': 'Aure/1.0 (app de casa)', 'Accept-Language': 'es'},
      ).timeout(const Duration(seconds: 4));
      final lista = jsonDecode(r.body) as List;
      if (lista.isEmpty) return null;
      final x = lista.first as Map;
      return (double.parse(x['lat'].toString()), double.parse(x['lon'].toString()));
    } catch (_) {
      return null;
    }
  }
}
