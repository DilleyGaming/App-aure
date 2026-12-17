import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Estilos de color de Auré. Todos mantienen la esencia (negro profundo y luz cálida):
///  - champán: el original, negro y oro champán.
///  - bronce: oro más oscuro y cálido.
///  - perla: blanco roto cálido sobre negro, muy sobrio.
///  - esmeralda: fondo verde muy profundo con acento esmeralda.
///  - azul: azul noche con acento azul.
/// Se aplica a la paleta semántica de la interfaz. El contenido con color real
/// (cámaras, carátulas, logos, perfiles y alertas) queda fuera por diseño.
enum Acento { champan, bronce, perla, esmeralda, azul }

class AcentoStore extends ChangeNotifier {
  AcentoStore._();

  static final AcentoStore i = AcentoStore._();
  static const _almacen = FlutterSecureStorage();

  Acento acento = Acento.champan;

  Future<void> cargar() async {
    final v = await _almacen.read(key: 'acento');
    // Los antiguos "rosa" y "plata" ya no existen: vuelven al champán.
    for (final a in Acento.values) {
      if (a.name == v) acento = a;
    }
  }

  Future<void> cambiar(Acento nuevo) async {
    acento = nuevo;
    notifyListeners();
    await _almacen.write(key: 'acento', value: nuevo.name);
  }

  static const _identidad = <double>[
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];

  /// Matrices calculadas para que cada color de la marca caiga en su versión del estilo
  /// (negro, paneles, oro, crema y grises), sin cambiar la luz ni el contraste.
  static List<double> matrizDe(Acento a) => switch (a) {
        Acento.champan => _identidad,
        Acento.bronce => const [
            0.793,
            -0.0517,
            0.2669,
            0,
            1.52,
            -0.3583,
            0.9084,
            0.4615,
            0,
            -1.86,
            -0.2305,
            -0.0614,
            1.3028,
            0,
            -6.24,
            0,
            0,
            0,
            1,
            0,
          ],
        Acento.perla => const [
            1.1276,
            0.0192,
            -0.1637,
            0,
            -0.28,
            0.3308,
            1.0653,
            -0.4161,
            0,
            1.16,
            0.7321,
            0.1744,
            0.0843,
            0,
            0.82,
            0,
            0,
            0,
            1,
            0,
          ],
        Acento.esmeralda => const [
            -0.7142718,
            -0.0403446,
            1.8550756,
            0,
            -15.4453475,
            0.3237881,
            0.9159603,
            -0.2732682,
            0,
            9.8749461,
            0.2409844,
            0.1159989,
            0.6558473,
            0,
            0.8865941,
            0,
            0,
            0,
            1,
            0,
          ],
        Acento.azul => const [
            -0.4589243,
            -0.0442214,
            1.5934398,
            0,
            -12.9769491,
            -0.2657820,
            0.9058720,
            0.3861469,
            0,
            -0.7058279,
            1.3841069,
            -0.0556982,
            -0.3916539,
            0,
            19.3097356,
            0,
            0,
            0,
            1,
            0,
          ],
      };

  List<double> get matriz => matrizDe(acento);

  /// La matriz contraria: deshace el estilo actual (para enseñar las muestras con su color real).
  List<double> get matrizInversa {
    final m = matriz;
    final a = [
      [m[0], m[1], m[2]],
      [m[5], m[6], m[7]],
      [m[10], m[11], m[12]],
    ];
    final b = [m[4], m[9], m[14]];
    final det = a[0][0] * (a[1][1] * a[2][2] - a[1][2] * a[2][1]) -
        a[0][1] * (a[1][0] * a[2][2] - a[1][2] * a[2][0]) +
        a[0][2] * (a[1][0] * a[2][1] - a[1][1] * a[2][0]);
    if (det.abs() < 1e-6) return _identidad;
    final inv = [
      [
        (a[1][1] * a[2][2] - a[1][2] * a[2][1]) / det,
        (a[0][2] * a[2][1] - a[0][1] * a[2][2]) / det,
        (a[0][1] * a[1][2] - a[0][2] * a[1][1]) / det,
      ],
      [
        (a[1][2] * a[2][0] - a[1][0] * a[2][2]) / det,
        (a[0][0] * a[2][2] - a[0][2] * a[2][0]) / det,
        (a[0][2] * a[1][0] - a[0][0] * a[1][2]) / det,
      ],
      [
        (a[1][0] * a[2][1] - a[1][1] * a[2][0]) / det,
        (a[0][1] * a[2][0] - a[0][0] * a[2][1]) / det,
        (a[0][0] * a[1][1] - a[0][1] * a[1][0]) / det,
      ],
    ];
    final off = [
      for (var r = 0; r < 3; r++)
        -(inv[r][0] * b[0] + inv[r][1] * b[1] + inv[r][2] * b[2]),
    ];
    return [
      inv[0][0],
      inv[0][1],
      inv[0][2],
      0,
      off[0],
      inv[1][0],
      inv[1][1],
      inv[1][2],
      0,
      off[1],
      inv[2][0],
      inv[2][1],
      inv[2][2],
      0,
      off[2],
      0,
      0,
      0,
      1,
      0,
    ];
  }
}

/// Aplica [matriz] a [color] con las mismas reglas de [ColorFilter.matrix].
///
/// Además de servir para validar las paletas, permite obtener el color final
/// de una muestra sin duplicar la lógica del filtro global.
Color transformarColor(Color color, List<double> matriz) {
  assert(matriz.length == 20, 'Una matriz de color debe tener 20 valores.');
  final value = color.toARGB32();
  final canales = <double>[
    ((value >> 16) & 0xFF).toDouble(),
    ((value >> 8) & 0xFF).toDouble(),
    (value & 0xFF).toDouble(),
    ((value >> 24) & 0xFF).toDouble(),
  ];

  int canal(int fila) {
    final inicio = fila * 5;
    final resultado = matriz[inicio] * canales[0] +
        matriz[inicio + 1] * canales[1] +
        matriz[inicio + 2] * canales[2] +
        matriz[inicio + 3] * canales[3] +
        matriz[inicio + 4];
    return resultado.round().clamp(0, 255).toInt();
  }

  return Color.fromARGB(canal(3), canal(0), canal(1), canal(2));
}

/// Color que resulta al pasar [color] por el filtro de [acento].
Color colorConAcento(Color color, Acento acento) =>
    transformarColor(color, AcentoStore.matrizDe(acento));

/// Muestra de cada estilo: (estilo, clave del nombre, fondo, acento).
const muestrasAcento = <(Acento, String, Color, Color)>[
  (Acento.champan, 'acento.champan', Color(0xFF0E0E10), Color(0xFFD4B57A)),
  (Acento.bronce, 'acento.bronce', Color(0xFF100D0B), Color(0xFFC18F5D)),
  (Acento.perla, 'acento.perla', Color(0xFF0D0E0F), Color(0xFFDED5C6)),
  (Acento.esmeralda, 'acento.esmeralda', Color(0xFF041710), Color(0xFF34D399)),
  (Acento.azul, 'acento.azul', Color(0xFF050E20), Color(0xFF4C9AFF)),
];

/// Compatibilidad para pantallas antiguas: la paleta se resuelve ahora en
/// los colores semánticos de la interfaz, no coloreando píxeles. Así nunca se alteran fotos ni marcas.
class FiltroAcento extends StatelessWidget {
  const FiltroAcento({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Marca contenido que debe conservar sus colores reales. Es deliberadamente
/// neutro: ya no existe un filtro global que haya que deshacer.
class SinFiltroAcento extends StatelessWidget {
  const SinFiltroAcento({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
