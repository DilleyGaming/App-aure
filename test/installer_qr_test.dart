import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/installer/box_qr_parser.dart';

void main() {
  test('acepta exclusivamente el formato canónico y HTTP local', () {
    final value = parseBoxQr(
        'aure-box://claim?v=1&base_url=http%3A%2F%2F192.168.1.20&box_id=box_123&claim_code=ABCDEFGH');
    expect(value.baseUrl.toString(), 'http://192.168.1.20');
    expect(value.boxId, 'box_123');
  });
  test('rechaza campos extra, repetidos, versión y HTTP público', () {
    for (final raw in [
      'aure-box://claim?v=1&base_url=https%3A%2F%2Fcasa.test&box_id=box_123&claim_code=ABCDEFGH&secret=x',
      'aure-box://claim?v=1&v=1&base_url=https%3A%2F%2Fcasa.test&box_id=box_123&claim_code=ABCDEFGH',
      'aure-box://claim?v=2&base_url=https%3A%2F%2Fcasa.test&box_id=box_123&claim_code=ABCDEFGH',
      'aure-box://claim?v=1&base_url=http%3A%2F%2Fexample.com&box_id=box_123&claim_code=ABCDEFGH',
    ]) {
      expect(() => parseBoxQr(raw), throwsA(isA<BoxQrFormatException>()));
    }
  });
}
