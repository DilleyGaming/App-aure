import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ExperienciaStore extends ChangeNotifier {
  ExperienciaStore._();

  static final i = ExperienciaStore._();
  static const _almacen = FlutterSecureStorage();

  bool simplificada = true;

  Future<void> cargar() async {
    simplificada = (await _almacen.read(key: 'experiencia_simplificada')) != '0';
  }

  Future<void> cambiar(bool valor) async {
    if (simplificada == valor) return;
    simplificada = valor;
    notifyListeners();
    await _almacen.write(key: 'experiencia_simplificada', value: valor ? '1' : '0');
  }
}
