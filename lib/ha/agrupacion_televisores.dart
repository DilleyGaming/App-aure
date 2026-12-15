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

/// Consolida las relaciones descubiertas desde varios mandos solo cuando
/// todas existen y apuntan al mismo reproductor. Un mando ambiguo o dos teles
/// distintas invalidan la relación completa.
String? relacionTeleUnica(Iterable<String?> relaciones) {
  final lista = relaciones.toList(growable: false);
  if (lista.isEmpty || lista.any((id) => id == null)) return null;
  final unicas = lista.whereType<String>().toSet();
  return unicas.length == 1 ? unicas.single : null;
}

List<GrupoTele> agruparTelevisores(
  Iterable<EndpointTele> todos, {
  String? relacionSinAreaId,
}) {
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
    if (entrada.key == null && relacionSinAreaId == null) continue;
    final indices = entrada.value;
    final anclas = <int>{
      for (final i in indices)
        if (_esAnclaFisica(endpoints[i])) raiz(i),
    };
    // En instalaciones reales el registro de Android TV puede no publicar
    // fabricante/modelo. El mando sigue siendo una relación explícita y segura:
    // si apunta a un único media_player, ese endpoint puede actuar como ancla.
    if (anclas.isEmpty && entrada.key == null && relacionSinAreaId != null) {
      final relacionados = indices.where((i) => endpoints[i].entityId == relacionSinAreaId).toList();
      if (relacionados.length == 1) anclas.add(raiz(relacionados.single));
    }
    if (anclas.length != 1) continue;
    final ancla = anclas.single;
    final fisicosGenericos = <int>{
      for (final i in indices)
        if (!_esEndpointAuxiliar(endpoints[i]) && !_esAnclaFisica(endpoints[i]) && raiz(i) != ancla) raiz(i),
    };
    // Admitimos como máximo un endpoint físico genérico de Android TV. Cast y
    // los reproductores universales se consideran auxiliares. Si hay dos
    // físicos genéricos, la instalación es ambigua y no se fusiona.
    if (fisicosGenericos.length > 1 ||
        fisicosGenericos.any((r) => !_esNombreGenericoTele(endpoints[indices.firstWhere((i) => raiz(i) == r)].nombre))) {
      continue;
    }
    if (entrada.key == null) {
      final relacionado = indices.where((i) => endpoints[i].entityId == relacionSinAreaId).toList();
      if (relacionado.length != 1) continue;
      final raizRelacionada = raiz(relacionado.single);
      // El mando puede compartir dispositivo con la integración del fabricante
      // o con el endpoint Android TV genérico. Ambas son relaciones explícitas.
      if (raizRelacionada != ancla && !fisicosGenericos.contains(raizRelacionada)) continue;

      final auxiliaresPorTipo = <String, Set<int>>{};
      for (final i in indices.where((i) => _esEndpointAuxiliar(endpoints[i]))) {
        auxiliaresPorTipo.putIfAbsent(_tipoAuxiliar(endpoints[i]), () => <int>{}).add(raiz(i));
      }
      // Dos Cast o dos reproductores universales diferentes podrían pertenecer
      // a televisores distintos todavía sin organizar.
      if (auxiliaresPorTipo.values.any((raices) => raices.length > 1)) continue;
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
  if (clase == 'speaker' || clase == 'receiver') return _esReproductorMusicalDeTele(e);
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
  return RegExp(r'(^| )(tv|tele|televisor|television|bravia)( |$)').hasMatch(texto) ||
      _pareceNombreMarcaModeloTele(e.nombre);
}

bool _esEndpointAuxiliar(EndpointTele e) {
  if (_esReproductorMusicalDeTele(e)) return true;
  final plataforma = _normalizar(e.plataforma ?? '');
  if (const {'cast', 'chromecast', 'universal', 'spotify', 'dlna digital media renderer'}.contains(plataforma)) {
    return true;
  }
  final nombre = _normalizar(e.nombre);
  return RegExp(r'(^| )(cast|chromecast)( |$)').hasMatch(nombre) ||
      nombre.contains('musica en la tele') ||
      nombre.contains('music on tv');
}

String _tipoAuxiliar(EndpointTele e) {
  final plataforma = _normalizar(e.plataforma ?? '');
  final nombre = _normalizar(e.nombre);
  if (_esReproductorMusicalDeTele(e)) {
    // Music Assistant puede publicar a la vez el reproductor de destino («TV»)
    // y otro que muestra la pista («Música en la tele»). Son dos capacidades
    // distintas de la misma televisión, no dos televisores físicos.
    return nombre.contains('musica') || nombre.contains('music')
        ? 'music_assistant_track'
        : 'music_assistant_tv';
  }
  if (plataforma == 'cast' ||
      plataforma == 'chromecast' ||
      RegExp(r'(^| )(cast|chromecast)( |$)').hasMatch(nombre)) {
    return 'cast';
  }
  return 'reproductor';
}

bool _esReproductorMusicalDeTele(EndpointTele e) {
  if (_normalizar(e.plataforma ?? '') != 'music assistant') return false;
  final nombre = _nombreBase(e.nombre);
  return const {
        'tv',
        'tele',
        'televisor',
        'television',
        'smart tv',
        'android tv',
        'google tv',
        'musica en la tele',
        'music on tv',
      }.contains(nombre) ||
      nombre.startsWith('musica en la tele ') ||
      nombre.startsWith('music on tv ');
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
  return const {'braviatv', 'samsungtv', 'webostv', 'lg webos'}.contains(plataforma) ||
      _pareceNombreMarcaModeloTele(e.nombre);
}

/// Reconoce nombres de hardware como «SONY KD-43XH8596» o «Samsung QE55S95»
/// incluso si la cuenta de Home Assistant no puede leer fabricante/modelo del
/// registro. Exige una marca separada y un token alfanumérico de modelo para no
/// convertir nombres genéricos («Televisión 2») en anclas físicas.
bool _pareceNombreMarcaModeloTele(String nombre) {
  final partes = _normalizar(nombre).split(' ').where((p) => p.isNotEmpty).toList();
  if (partes.length < 2) return false;
  final marca = partes.first;
  if (marca == 'sony' && partes.length >= 3) {
    final familia = partes[1];
    final modeloSeparado = partes[2];
    if (const {'kd', 'kdl', 'xr'}.contains(familia) &&
        RegExp(r'[a-z]').hasMatch(modeloSeparado) &&
        RegExp(r'[0-9]').hasMatch(modeloSeparado)) {
      return true;
    }
  }
  if (marca == 'samsung' && partes.length >= 3) {
    final familia = partes[1];
    final modeloSeparado = partes[2];
    if (const {'qe', 'qn', 'ue', 'un', 'ua'}.contains(familia) &&
        RegExp(r'[a-z]').hasMatch(modeloSeparado) &&
        RegExp(r'[0-9]').hasMatch(modeloSeparado)) {
      return true;
    }
  }
  final modelos = partes.skip(1).where((p) =>
      p.length >= 4 && RegExp(r'[a-z]').hasMatch(p) && RegExp(r'[0-9]').hasMatch(p));
  for (final modelo in modelos) {
    if (marca == 'sony' && RegExp(r'^(kd|kdl|xr)').hasMatch(modelo)) return true;
    if (marca == 'samsung' && RegExp(r'^(qe|qn|ue|un|ua)').hasMatch(modelo)) return true;
    if (marca == 'lg' && (RegExp(r'^\d').hasMatch(modelo) || modelo.startsWith('oled'))) return true;
    if (const {
      'philips',
      'panasonic',
      'tcl',
      'hisense',
      'sharp',
      'toshiba',
      'xiaomi',
      'grundig',
      'blaupunkt',
      'vizio',
    }.contains(marca) && RegExp(r'^\d').hasMatch(modelo)) {
      return true;
    }
  }
  return false;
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
  if (base == 'television' || base == 'televisor') {
    puntos += 110;
  } else if (base == 'tv' || base == 'tele') {
    puntos += 100;
  }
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
