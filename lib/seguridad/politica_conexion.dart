import 'dart:io';

/// Política de transporte para no enviar credenciales de Home Assistant por
/// redes externas sin cifrar. HTTP se conserva únicamente para una instalación
/// local explícita o para el rango que usa Tailscale cuando el usuario lo indica
/// como acceso remoto. Tailscale debe estar activo para proteger ese tráfico.
class PoliticaConexion {
  PoliticaConexion._();

  /// HTTP en el campo de acceso exterior solo es admisible para el rango de
  /// Tailscale. Este código permite que la interfaz señale ese campo concreto
  /// en vez de convertir el rechazo en un error de conexión genérico.
  static const errorHttpExteriorNoTailscale = 'http_external_not_tailscale';

  static bool hostLocal(String host) {
    final h = host.toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
    if (h == 'localhost' || h.endsWith('.local')) return true;

    final ip = InternetAddress.tryParse(h);
    if (ip == null) return false;
    if (ip.isLoopback || ip.isLinkLocal) return true;
    final bytes = ip.rawAddress;
    if (ip.type == InternetAddressType.IPv4) {
      final a = bytes[0];
      final b = bytes[1];
      return a == 10 ||
          a == 127 ||
          (a == 100 && b >= 64 && b <= 127) ||
          (a == 169 && b == 254) ||
          (a == 172 && b >= 16 && b <= 31) ||
          (a == 192 && b == 168);
    }
    if (ip.type == InternetAddressType.IPv6) {
      // fc00::/7: direcciones locales únicas. InternetAddress ya ha validado
      // que se trata de un literal IPv6, no de un dominio que empiece por fc/fd.
      return (bytes[0] & 0xfe) == 0xfc;
    }
    return false;
  }

  /// Tailscale asigna IPv4 del rango compartido 100.64.0.0/10. La pertenencia
  /// al rango no sustituye a tener Tailscale conectado en el dispositivo.
  static bool hostTailscale(String host) {
    final h = host.toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
    final ip = InternetAddress.tryParse(h);
    if (ip == null || ip.type != InternetAddressType.IPv4) return false;
    final bytes = ip.rawAddress;
    return bytes[0] == 100 && bytes[1] >= 64 && bytes[1] <= 127;
  }

  /// Devuelve un código de error estable o null cuando la dirección es segura.
  /// Una dirección exterior solo puede usar HTTP si es una IP de Tailscale.
  static String? validar(String valor, {bool exterior = false}) {
    final uri = Uri.tryParse(valor.trim());
    if (uri == null || uri.host.isEmpty) return 'invalid';
    if (uri.userInfo.isNotEmpty) return 'credentials';
    if (uri.scheme != 'http' && uri.scheme != 'https') return 'scheme';
    if (uri.scheme == 'http') {
      if (exterior && !hostTailscale(uri.host)) return errorHttpExteriorNoTailscale;
      if (!exterior && !hostLocal(uri.host)) return 'insecure';
    }
    return null;
  }

  /// Normaliza una pareja ya guardada. Una dirección local insegura invalida
  /// la conexión completa; una dirección exterior insegura se pone en cuarentena.
  static List<String>? direccionesSeguras(String casa, [String fuera = '']) {
    if (validar(casa) != null) return null;
    return [
      casa,
      if (fuera.isNotEmpty && validar(fuera, exterior: true) == null) fuera,
    ];
  }
}
