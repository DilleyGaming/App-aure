/// Dominio estable de Auré Conecta.
///
/// Este archivo no conoce widgets, Home Assistant ni plugins. El catálogo puede
/// reemplazarse en el futuro por uno firmado y remoto sin reescribir la pantalla.
enum CategoriaConecta {
  hogar,
  musica,
  entretenimiento,
  movilidad,
  compras,
  bienestar,
  productividad,
  otros,
}

enum MetodoConecta {
  homeAssistant,
  matter,
  qr,
  oauth,
  redLocal,
  bluetooth,
}

enum EtapaConector { disponible, beta, proximamente }

class ConectorAure {
  const ConectorAure({
    required this.id,
    required this.nombre,
    required this.descripcionClave,
    required this.categoria,
    required this.metodos,
    required this.etapa,
    this.aliases = const [],
    this.capacidadesClaves = const [],
    this.servicio,
  });

  /// Identificador técnico estable. Nunca depende del nombre traducido.
  final String id;
  final String nombre;
  final String descripcionClave;
  final CategoriaConecta categoria;
  final List<MetodoConecta> metodos;
  final EtapaConector etapa;
  final List<String> aliases;
  final List<String> capacidadesClaves;

  /// Nombre entendido por el backend de servicios, cuando existe.
  final String? servicio;
}

/// Catálogo editorial integrado en la app.
///
/// `proximamente` no significa que exista una integración. Sirve para reconocer
/// lo que el cliente pide y convertirlo en una solicitud concreta, sin prometer.
const catalogoAure = <ConectorAure>[
  ConectorAure(
    id: 'home-assistant',
    nombre: 'Auré Hub',
    descripcionClave: 'conecta.item.ha',
    categoria: CategoriaConecta.hogar,
    metodos: [MetodoConecta.homeAssistant, MetodoConecta.redLocal],
    etapa: EtapaConector.disponible,
    aliases: ['ha', 'casa', 'domotica', 'domótica', 'dispositivos'],
    capacidadesClaves: ['conecta.cap.dispositivos', 'conecta.cap.local'],
  ),
  ConectorAure(
    id: 'matter',
    nombre: 'Matter',
    descripcionClave: 'conecta.item.matter',
    categoria: CategoriaConecta.hogar,
    metodos: [MetodoConecta.matter, MetodoConecta.qr],
    etapa: EtapaConector.beta,
    aliases: ['codigo matter', 'código matter', 'qr matter', 'thread'],
    capacidadesClaves: ['conecta.cap.dispositivos', 'conecta.cap.local'],
  ),
  ConectorAure(
    id: 'spotify',
    nombre: 'Spotify',
    descripcionClave: 'conecta.item.spotify',
    categoria: CategoriaConecta.musica,
    metodos: [MetodoConecta.oauth],
    etapa: EtapaConector.beta,
    aliases: ['musica', 'música', 'music', 'musique', 'музыка', 'موسيقى', 'संगीत', 'canciones', 'spotify connect'],
    capacidadesClaves: ['conecta.cap.musica', 'conecta.cap.cuenta'],
    servicio: 'Spotify',
  ),
  ConectorAure(
    id: 'philips-hue',
    nombre: 'Philips Hue',
    descripcionClave: 'conecta.item.luces',
    categoria: CategoriaConecta.hogar,
    metodos: [MetodoConecta.homeAssistant, MetodoConecta.matter, MetodoConecta.redLocal],
    etapa: EtapaConector.proximamente,
    aliases: ['hue', 'luces philips', 'bombillas'],
    capacidadesClaves: ['conecta.cap.luces'],
  ),
  ConectorAure(
    id: 'aqara',
    nombre: 'Aqara',
    descripcionClave: 'conecta.item.sensores',
    categoria: CategoriaConecta.hogar,
    metodos: [MetodoConecta.matter, MetodoConecta.homeAssistant],
    etapa: EtapaConector.proximamente,
    aliases: ['xiaomi aqara', 'sensor', 'sensores'],
    capacidadesClaves: ['conecta.cap.dispositivos'],
  ),
  ConectorAure(
    id: 'ikea-home-smart',
    nombre: 'IKEA Home smart',
    descripcionClave: 'conecta.item.luces',
    categoria: CategoriaConecta.hogar,
    metodos: [MetodoConecta.matter, MetodoConecta.homeAssistant],
    etapa: EtapaConector.proximamente,
    aliases: ['ikea', 'tradfri', 'dirigera'],
    capacidadesClaves: ['conecta.cap.luces'],
  ),
  ConectorAure(
    id: 'sonos',
    nombre: 'Sonos',
    descripcionClave: 'conecta.item.altavoces',
    categoria: CategoriaConecta.musica,
    metodos: [MetodoConecta.homeAssistant, MetodoConecta.redLocal],
    etapa: EtapaConector.proximamente,
    aliases: ['altavoz', 'altavoces'],
    capacidadesClaves: ['conecta.cap.musica'],
  ),
  ConectorAure(
    id: 'apple-music',
    nombre: 'Apple Music',
    descripcionClave: 'conecta.item.musica',
    categoria: CategoriaConecta.musica,
    metodos: [MetodoConecta.oauth],
    etapa: EtapaConector.proximamente,
    aliases: ['itunes', 'musica apple', 'música apple'],
    capacidadesClaves: ['conecta.cap.musica', 'conecta.cap.cuenta'],
  ),
  ConectorAure(
    id: 'netflix',
    nombre: 'Netflix',
    descripcionClave: 'conecta.item.streaming',
    categoria: CategoriaConecta.entretenimiento,
    metodos: [MetodoConecta.homeAssistant, MetodoConecta.redLocal],
    etapa: EtapaConector.proximamente,
    aliases: ['series', 'peliculas', 'películas', 'movies', 'films', 'фильмы', 'أفلام', 'फ़िल्में', 'television', 'televisión'],
    capacidadesClaves: ['conecta.cap.tele'],
  ),
  ConectorAure(
    id: 'roborock',
    nombre: 'Roborock',
    descripcionClave: 'conecta.item.aspirador',
    categoria: CategoriaConecta.hogar,
    metodos: [MetodoConecta.homeAssistant, MetodoConecta.oauth],
    etapa: EtapaConector.proximamente,
    aliases: ['robot aspirador', 'aspiradora', 'vacuum', 'aspirateur', 'пылесос', 'مكنسة', 'वैक्यूम', 'xiaomi vacuum', 'roomba'],
    capacidadesClaves: ['conecta.cap.limpieza'],
  ),
  ConectorAure(
    id: 'cabify',
    nombre: 'Cabify',
    descripcionClave: 'conecta.item.transporte',
    categoria: CategoriaConecta.movilidad,
    metodos: [MetodoConecta.oauth],
    etapa: EtapaConector.proximamente,
    aliases: ['taxi', 'coche', 'viaje'],
    capacidadesClaves: ['conecta.cap.movilidad', 'conecta.cap.cuenta'],
    servicio: 'Cabify',
  ),
  ConectorAure(
    id: 'glovo',
    nombre: 'Glovo',
    descripcionClave: 'conecta.item.comida',
    categoria: CategoriaConecta.compras,
    metodos: [MetodoConecta.oauth],
    etapa: EtapaConector.proximamente,
    aliases: ['comida', 'food', 'repas', 'еда', 'طعام', 'खाना', 'delivery', 'restaurante'],
    capacidadesClaves: ['conecta.cap.pedidos', 'conecta.cap.cuenta'],
    servicio: 'Glovo',
  ),
  ConectorAure(
    id: 'google-calendar',
    nombre: 'Google Calendar',
    descripcionClave: 'conecta.item.calendario',
    categoria: CategoriaConecta.productividad,
    metodos: [MetodoConecta.oauth],
    etapa: EtapaConector.proximamente,
    aliases: ['calendar', 'calendario', 'calendrier', 'календарь', 'تقويم', 'कैलेंडर', 'agenda google'],
    capacidadesClaves: ['conecta.cap.agenda', 'conecta.cap.cuenta'],
  ),
  ConectorAure(
    id: 'tesla',
    nombre: 'Tesla',
    descripcionClave: 'conecta.item.coche',
    categoria: CategoriaConecta.movilidad,
    metodos: [MetodoConecta.oauth],
    etapa: EtapaConector.proximamente,
    aliases: ['coche electrico', 'coche eléctrico', 'vehiculo', 'vehículo'],
    capacidadesClaves: ['conecta.cap.coche', 'conecta.cap.cuenta'],
  ),
];

String normalizarBusqueda(String texto) {
  var valor = texto.toLowerCase().trim();
  const cambios = {
    'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a',
    'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e',
    'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i',
    'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o',
    'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u',
    'ñ': 'n', 'ç': 'c',
  };
  cambios.forEach((origen, destino) => valor = valor.replaceAll(origen, destino));
  // Conserva alfabetos no latinos. Solo unifica separadores y puntuación.
  return valor
      .replaceAll(RegExp(r'[\s\-_/.,;:()\[\]{}!?¿¡"“”«»]+', unicode: true), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+', unicode: true), ' ');
}

List<ConectorAure> buscarConectores(
  String consulta, {
  Iterable<ConectorAure> catalogo = catalogoAure,
  CategoriaConecta? categoria,
}) {
  final q = normalizarBusqueda(consulta);
  final tokens = q.isEmpty ? const <String>[] : q.split(' ');
  final puntuados = <(ConectorAure, int)>[];
  for (final conector in catalogo) {
    if (categoria != null && conector.categoria != categoria) continue;
    final nombre = normalizarBusqueda(conector.nombre);
    final aliases = conector.aliases.map(normalizarBusqueda).toList();
    final texto = '$nombre ${aliases.join(' ')} ${conector.id.replaceAll('-', ' ')}';
    if (tokens.isNotEmpty && !tokens.every(texto.contains)) continue;
    var puntos = 0;
    if (q.isEmpty) {
      puntos = switch (conector.etapa) {
        EtapaConector.disponible => 30,
        EtapaConector.beta => 20,
        EtapaConector.proximamente => 10,
      };
    } else {
      if (nombre == q) puntos += 100;
      if (nombre.startsWith(q)) puntos += 60;
      if (aliases.contains(q)) puntos += 80;
      puntos += tokens.where(nombre.contains).length * 12;
      puntos += tokens.where((token) => aliases.any((a) => a.contains(token))).length * 8;
    }
    puntuados.add((conector, puntos));
  }
  puntuados.sort((a, b) {
    final porPuntos = b.$2.compareTo(a.$2);
    return porPuntos != 0 ? porPuntos : a.$1.nombre.compareTo(b.$1.nombre);
  });
  return puntuados.map((e) => e.$1).toList(growable: false);
}
