import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/installer/box_qr_parser.dart';

void main() {
  const fingerprint =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const claimCode = 'AUREFACTORYCODE000000000001';

  test('acepta exclusivamente v2, HTTPS local y huella SHA-256', () {
    final value = parseBoxQr(
        'aure-box://claim?v=2&base_url=https%3A%2F%2F192.168.1.20&box_id=box_123&claim_code=$claimCode&sha256_fingerprint=$fingerprint');
    expect(value.baseUrl.toString(), 'https://192.168.1.20');
    expect(value.boxId, 'box_123');
    expect(value.claimCode, claimCode);
    expect(value.fingerprint, fingerprint);
  });

  test('rechaza campos extra, repetidos, versión, HTTP y huella inválida', () {
    for (final raw in [
      'aure-box://claim?v=2&base_url=https%3A%2F%2Faure.local&box_id=box_123&claim_code=$claimCode&sha256_fingerprint=$fingerprint&secret=x',
      'aure-box://claim?v=2&v=2&base_url=https%3A%2F%2Faure.local&box_id=box_123&claim_code=$claimCode&sha256_fingerprint=$fingerprint',
      'aure-box://claim?v=1&base_url=https%3A%2F%2Faure.local&box_id=box_123&claim_code=$claimCode&sha256_fingerprint=$fingerprint',
      'aure-box://claim?v=2&base_url=http%3A%2F%2F192.168.1.20&box_id=box_123&claim_code=$claimCode&sha256_fingerprint=$fingerprint',
      'aure-box://claim?v=2&base_url=https%3A%2F%2Faure.local&box_id=box_123&claim_code=$claimCode&sha256_fingerprint=abcd',
    ]) {
      expect(() => parseBoxQr(raw), throwsA(isA<BoxQrFormatException>()));
    }
  });

  test('acepta los límites de 24 y 32 caracteres', () {
    for (final valid in [
      'AAAAAAAAAAAAAAAAAAAAAAAA',
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    ]) {
      final raw =
          'aure-box://claim?v=2&base_url=https%3A%2F%2F192.168.1.20&box_id=box_123&claim_code=$valid&sha256_fingerprint=$fingerprint';
      expect(parseBoxQr(raw).claimCode, valid);
    }
  });

  test('el código de fábrica exige 24-32 caracteres A-Z0-9', () {
    for (final invalid in [
      'AAAAAAAAAAAAAAAAAAAAAAA',
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      'abcdefghijklmnopqrstuvwx',
      'AAAAAAAAAAAAAAAAAAAAAAA-',
    ]) {
      final raw =
          'aure-box://claim?v=2&base_url=https%3A%2F%2F192.168.1.20&box_id=box_123&claim_code=$invalid&sha256_fingerprint=$fingerprint';
      expect(() => parseBoxQr(raw), throwsA(isA<BoxQrFormatException>()));
    }
  });
}
