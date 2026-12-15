/// Política de transporte para no enviar credenciales de Home Assistant por
/// redes externas sin cifrar. HTTP se conserva únicamente para una instalación
/// local explícita (IP privada, loopback o nombre .local).
class PoliticaConexion {
  PoliticaConexion._();

  static bool hostLocal(String host) {
    final h = host.toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
    if (h == 'localhost' || h.endsWith('.local')) return true;
    if (h == '::1' || h.startsWith('fe80:') || h.startsWith('fc') || h.startsWith('fd')) return true;

    final partes = h.split('.');
    if (partes.length != 4) return false;
    final numeros = partes.map(int.tryParse).toList();
    if (numeros.any((n) => n == null || n! < 0 || n > 255)) return false;
    final a = numeros[0]!;
    final b = numeros[1]!;
    return a == 10 ||
        a == 127 ||
        (a == 169 && b == 254) ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168);
  }

  /// Devuelve un código de error estable o null cuando la dirección es segura.
  /// Una dirección exterior nunca puede usar HTTP, aunque apunte a una IP privada.
  static String? validar(String valor, {bool exterior = false}) {
    final uri = Uri.tryParse(valor.trim());
    if (uri == null || uri.host.isEmpty) return 'invalid';
    if (uri.userInfo.isNotEmpty) return 'credentials';
    if (uri.scheme != 'http' && uri.scheme != 'https') return 'scheme';
    if (uri.scheme == 'http' && (exterior || !hostLocal(uri.host))) return 'insecure';
    return null;
  }
}
