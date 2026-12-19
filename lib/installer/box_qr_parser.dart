import 'dart:io';

import 'installer_models.dart';

class BoxQrFormatException implements Exception {
  const BoxQrFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Canonical sticker format (v2 requires a SHA-256 TLS leaf/public-key pin).
BoxQrPayload parseBoxQr(String raw) {
  if (raw != raw.trim() || raw.length > 1536) {
    throw const BoxQrFormatException('QR no válido');
  }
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
  const allowed = {
    'v',
    'base_url',
    'box_id',
    'claim_code',
    'sha256_fingerprint'
  };
  if (uri.queryParametersAll.keys.any((key) => !allowed.contains(key)) ||
      uri.queryParametersAll.values.any((values) => values.length != 1) ||
      !uri.queryParametersAll.keys.toSet().containsAll(allowed)) {
    throw const BoxQrFormatException('El QR de caja tiene campos no válidos');
  }
  if (uri.queryParameters['v'] != '2') {
    throw const BoxQrFormatException('Versión de QR no compatible');
  }
  final base = Uri.tryParse(uri.queryParameters['base_url']!);
  final boxId = uri.queryParameters['box_id']!;
  final claim = uri.queryParameters['claim_code']!;
  final rawFingerprint = uri.queryParameters['sha256_fingerprint']!;
  final fingerprint = normalizeFingerprint(rawFingerprint);
  if (base == null || !isTrustedBoxOrigin(base)) {
    throw const BoxQrFormatException('Dirección de caja no segura');
  }
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{5,63}$').hasMatch(boxId) ||
      !RegExp(r'^[A-Z0-9]{24,32}$').hasMatch(claim) ||
      !RegExp(r'^[A-Fa-f0-9]{64}$').hasMatch(rawFingerprint) ||
      !RegExp(r'^[a-f0-9]{64}$').hasMatch(fingerprint)) {
    throw const BoxQrFormatException(
        'Identificador o huella de caja no válido');
  }
  return BoxQrPayload(
      baseUrl: base.replace(path: ''),
      boxId: boxId,
      claimCode: claim,
      fingerprint: fingerprint);
}

String normalizeFingerprint(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-f0-9]'), '');

/// Only HTTPS private/link-local literals or trusted mDNS `.local` discovery names.
/// Arbitrary public HTTPS hosts, localhost and all cleartext origins are rejected.
bool isTrustedBoxOrigin(Uri uri) {
  if (uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.userInfo.isNotEmpty ||
      uri.query.isNotEmpty ||
      uri.fragment.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/')) return false;
  final host = uri.host.toLowerCase();
  if (host.endsWith('.local') && host.length > '.local'.length) return true;
  final address = InternetAddress.tryParse(host);
  if (address == null) return false;
  if (address.type == InternetAddressType.IPv4) {
    final o = address.rawAddress;
    return o[0] == 10 ||
        (o[0] == 172 && o[1] >= 16 && o[1] <= 31) ||
        (o[0] == 192 && o[1] == 168) ||
        (o[0] == 169 && o[1] == 254);
  }
  final b = address.rawAddress;
  // RFC4193 unique-local fc00::/7 and RFC4291 link-local fe80::/10.
  return (b[0] & 0xfe) == 0xfc || (b[0] == 0xfe && (b[1] & 0xc0) == 0x80);
}
