/// Agrupa las distintas entidades que Home Assistant puede publicar para una
/// misma televisión (control del fabricante, Android TV, Cast, reproductor
/// universal, etc.).
///
/// La lógica es independiente de marcas concretas: primero usa la relación con
/// el dispositivo físico del registro de Home Assistant, después coincidencias
/// seguras de nombre/modelo y, solo cuando hay una única televisión física
/// identificable en una estancia, incorpora sus endpoints auxiliares.
class EndpointTele {
  const EndpointTele({
    required this.entityId,
    required this.nombre,
    this.dispositivoId,
    this.areaId,
    this.plataforma,
    this.claseDispositivo,
    this.fabricante,
    this.modelo,
    this.estado = 'unknown',
  });

  final String entityId;
  final String nombre;
  final String? dispositivoId;
  final String? areaId;
  final String? plataforma;
  final String? claseDispositivo;
  final String? fabricante;
  final String? modelo;
  final String estado;
}

class GrupoTele {
  const GrupoTele({required this.nombre, required this.principal, required this.endpoints});

  final String nombre;
  final EndpointTele principal;
  final List<EndpointTele> endpoints;
}

List<GrupoTele> agruparTelevisores(Iterable<EndpointTele> todos) {
  final endpoints = todos.where(_esTelevision).toList(growable: false);
  if (endpoints.isEmpty) return const [];

  final padres = List<int>.generate(endpoints.length, (i) => i);

  int raiz(int i) {
    var actual = i;
    while (padres[actual] != actual) {
      padres[actual] = padres[padres[actual]];
      actual = padres[actual];
    }
    return actual;
  }

  void unir(int a, int b) {
    final ra = raiz(a);
    final rb = raiz(b);
    if (ra != rb) padres[rb] = ra;
  }

  for (var i = 0; i < endpoints.length; i++) {
    for (var j = i + 1; j < endpoints.length; j++) {
      final a = endpoints[i];
      final b = endpoints[j];
      final mismoDispositivo = a.dispositivoId != null &&
          a.dispositivoId!.isNotEmpty &&
          a.dispositivoId == b.dispositivoId;
      if (mismoDispositivo) {
        unir(i, j);
        continue;
      }
      // Sin estancia asignada no usamos nombres genéricos para relacionar
      // dispositivos: puede haber varias «Televisión» todavía sin organizar.
      if (a.areaId == null || a.areaId != b.areaId) continue;

      final nombreA = _nombreBase(a.nombre);
      final nombreB = _nombreBase(b.nombre);
      final mismoNombre = nombreA.isNotEmpty && nombreA == nombreB;
      // Un nombre compartido solo relaciona un endpoint físico con uno auxiliar
      // (por ejemplo «Salón» y «Salón (Cast)»). Dos dispositivos físicos nunca
      // se unen por llamarse igual ni por ser del mismo modelo.
      if (mismoNombre && _esEndpointAuxiliar(a) != _esEndpointAuxiliar(b)) unir(i, j);
    }
  }

  // Un endpoint de Cast o un reproductor universal puede aparecer como otro
  // dispositivo. Solo lo incorporamos automáticamente cuando en esa estancia
  // existe una única televisión con identidad física clara. Con dos televisores
  // reales evitamos adivinar y las mantenemos separadas.
  final porArea = <String?, List<int>>{};
  for (var i = 0; i < endpoints.length; i++) {
    porArea.putIfAbsent(endpoints[i].areaId, () => []).add(i);
  }
  for (final entrada in porArea.entries) {
    if (entrada.key == null) continue;
    final indices = entrada.value;
    final anclas = <int>{
      for (final i in indices)
        if (_esAnclaFisica(endpoints[i])) raiz(i),
    };
    if (anclas.length != 1) continue;
    final ancla = anclas.single;
    final fisicosGenericos = <int>{
      for (final i in indices)
        if (!_esEndpointAuxiliar(endpoints[i]) && !_esAnclaFisica(endpoints[i]) && raiz(i) != ancla) raiz(i),
    };
    // Admitimos como máximo el endpoint físico genérico de esa misma TV
    // (habitualmente Android TV llamado simplemente «Televisión»). Si hay más,
    // la estancia es ambigua y no se fusiona nada automáticamente.
    if (fisicosGenericos.length > 1 ||
        fisicosGenericos.any((r) => !_esNombreGenericoTele(endpoints[indices.firstWhere((i) => raiz(i) == r)].nombre))) {
      continue;
    }
    for (final i in indices) {
      if (raiz(i) != ancla) unir(ancla, i);
    }
  }

  final grupos = <int, List<EndpointTele>>{};
  for (var i = 0; i < endpoints.length; i++) {
    grupos.putIfAbsent(raiz(i), () => []).add(endpoints[i]);
  }

  final resultado = <GrupoTele>[
    for (final grupo in grupos.values)
      GrupoTele(
        nombre: _nombreVisible(grupo),
        principal: _principal(grupo),
        endpoints: List.unmodifiable(grupo),
      ),
  ];
  resultado.sort((a, b) => a.nombre.compareTo(b.nombre));
  return resultado;
}

bool _esTelevision(EndpointTele e) {
  final clase = _normalizar(e.claseDispositivo ?? '');
  if (clase == 'speaker' || clase == 'receiver') return false;
  if (clase == 'tv' || clase == 'television') return true;

  final plataforma = _normalizar(e.plataforma ?? '');
  const plataformasTele = {
    'androidtv',
    'android tv',
    'braviatv',
    'samsungtv',
    'webostv',
    'lg webos',
    'roku',
    'fire tv',
  };
  if (plataformasTele.contains(plataforma)) return true;

  final texto = _normalizar('${e.nombre} ${e.entityId}');
  return RegExp(r'(^| )(tv|tele|televisor|television|bravia)( |$)').hasMatch(texto);
}

bool _esEndpointAuxiliar(EndpointTele e) {
  final plataforma = _normalizar(e.plataforma ?? '');
  if (const {'cast', 'chromecast', 'universal', 'spotify', 'dlna digital media renderer'}.contains(plataforma)) {
    return true;
  }
  final nombre = _normalizar(e.nombre);
  return RegExp(r'(^| )(cast|chromecast)( |$)').hasMatch(nombre) ||
      nombre.contains('musica en la tele') ||
      nombre.contains('music on tv');
}

bool _esNombreGenericoTele(String nombre) {
  final base = _nombreBase(nombre);
  return const {'tv', 'tele', 'televisor', 'television', 'smart tv', 'android tv', 'google tv'}.contains(base);
}

bool _esAnclaFisica(EndpointTele e) {
  final modelo = _normalizar(e.modelo ?? '');
  final fabricante = _normalizar(e.fabricante ?? '');
  if (modelo.length >= 4 && fabricante.isNotEmpty) return true;
  final plataforma = _normalizar(e.plataforma ?? '');
  return const {'braviatv', 'samsungtv', 'webostv', 'lg webos'}.contains(plataforma);
}

EndpointTele _principal(List<EndpointTele> grupo) {
  final ordenados = [...grupo]
    ..sort((a, b) => _puntosPrincipal(b).compareTo(_puntosPrincipal(a)));
  return ordenados.first;
}

int _puntosPrincipal(EndpointTele e) {
  var puntos = 0;
  if (e.estado == 'playing') puntos += 100;
  if (e.estado == 'on') puntos += 40;
  final plataforma = _normalizar(e.plataforma ?? '');
  if (const {'androidtv', 'android tv', 'braviatv', 'samsungtv', 'webostv', 'lg webos'}.contains(plataforma)) {
    puntos += 30;
  }
  if (plataforma == 'cast') puntos += 10;
  return puntos;
}

String _nombreVisible(List<EndpointTele> grupo) {
  final nombres = grupo.map((e) => e.nombre.trim()).where((n) => n.isNotEmpty).toList();
  nombres.sort((a, b) {
    final puntos = _puntosNombre(b).compareTo(_puntosNombre(a));
    return puntos != 0 ? puntos : a.length.compareTo(b.length);
  });
  return nombres.isEmpty ? 'Televisión' : _limpiarSufijo(nombres.first);
}

int _puntosNombre(String nombre) {
  final base = _normalizar(_limpiarSufijo(nombre));
  var puntos = 0;
  if (const {'tv', 'tele', 'televisor', 'television'}.contains(base)) puntos += 100;
  if (!RegExp(r'\d').hasMatch(base)) puntos += 20;
  if (!base.contains('musica') && !base.contains('music')) puntos += 10;
  if (!RegExp(r'(^| )(cast|chromecast)( |$)').hasMatch(_normalizar(nombre))) puntos += 5;
  return puntos;
}

String _nombreBase(String nombre) => _normalizar(_limpiarSufijo(nombre));

String _limpiarSufijo(String nombre) => nombre
    .replaceAll(RegExp(r'\s*[\[(](cast|chromecast|android\s*tv|google\s*tv)[\])][\s]*$', caseSensitive: false), '')
    .replaceAll(RegExp(r'\s+[-–—]\s*(cast|chromecast|android\s*tv|google\s*tv)\s*$', caseSensitive: false), '')
    .trim();

String _normalizar(String valor) {
  var texto = valor.toLowerCase().trim();
  const cambios = {
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
    'ç': 'c',
  };
  cambios.forEach((origen, destino) => texto = texto.replaceAll(origen, destino));
  return texto
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
}
