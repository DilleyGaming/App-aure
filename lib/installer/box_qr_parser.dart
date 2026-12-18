import 'installer_models.dart';

class BoxQrFormatException implements Exception {
  const BoxQrFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Canonical box sticker format:
/// `aure-box://claim?v=1&base_url=https%3A...&box_id=...&claim_code=...`.
/// Unknown/duplicate fields, fragments, user-info and unsafe public HTTP URLs are rejected.
BoxQrPayload parseBoxQr(String raw) {
  if (raw != raw.trim() || raw.length > 1024)
    throw const BoxQrFormatException('QR no válido');
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'aure-box' ||
      uri.host != 'claim' ||
      uri.path.isNotEmpty ||
      uri.fragment.isNotEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.port != 0) {
    throw const BoxQrFormatException('Este no es un QR de caja Auré');
  }
  const allowed = {'v', 'base_url', 'box_id', 'claim_code'};
  if (uri.queryParametersAll.keys.any((key) => !allowed.contains(key)) ||
      uri.queryParametersAll.values.any((values) => values.length != 1) ||
      !uri.queryParametersAll.keys.toSet().containsAll(allowed)) {
    throw const BoxQrFormatException('El QR de caja tiene campos no válidos');
  }
  if (uri.queryParameters['v'] != '1')
    throw const BoxQrFormatException('Versión de QR no compatible');
  final base = Uri.tryParse(uri.queryParameters['base_url']!);
  final boxId = uri.queryParameters['box_id']!;
  final claim = uri.queryParameters['claim_code']!;
  if (base == null ||
      !base.hasAuthority ||
      base.userInfo.isNotEmpty ||
      base.fragment.isNotEmpty ||
      base.query.isNotEmpty ||
      (base.scheme != 'https' &&
          !(base.scheme == 'http' && _localHost(base.host)))) {
    throw const BoxQrFormatException('Dirección de caja no segura');
  }
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{5,63}$').hasMatch(boxId) ||
      !RegExp(r'^[A-Z0-9]{8,32}$').hasMatch(claim)) {
    throw const BoxQrFormatException('Identificador de caja no válido');
  }
  return BoxQrPayload(
      baseUrl: base.replace(path: base.path.replaceAll(RegExp(r'/$'), '')),
      boxId: boxId,
      claimCode: claim);
}

bool _localHost(String host) {
  final h = host.toLowerCase();
  if (h == 'localhost' || h.endsWith('.local')) return true;
  final parts = h.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((e) => e == null || e < 0 || e > 255)) {
    return false;
  }
  final octets = parts.cast<int>();
  return octets[0] == 10 ||
      octets[0] == 127 ||
      (octets[0] == 192 && octets[1] == 168) ||
      (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31);
}
