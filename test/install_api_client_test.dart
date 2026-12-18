import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_application_1/installer/install_api_client.dart';

void main() {
  test('cliente usa token actual, proxy Auré y payload de descubrimiento',
      () async {
    var token = 'one';
    final requests = <http.Request>[];
    final client = InstallApiClient(
        baseUrl: () => 'https://casa.test',
        accessToken: () => token,
        httpClient: MockClient((r) async {
          requests.add(r);
          return http.Response(jsonEncode({'devices': []}), 200);
        }));
    await client.discover(protocol: 'zigbee');
    token = 'two';
    await client.identify('light.one');
    expect(requests[0].url.path, '/api/aure/v1/install/discover');
    expect(jsonDecode(requests[0].body)['seconds'], 240);
    expect(requests[0].headers['authorization'], 'Bearer one');
    expect(requests[1].headers['authorization'], 'Bearer two');
  });
}
