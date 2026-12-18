import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'installer_models.dart';

class InstallApiException implements Exception {
  const InstallApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

abstract class InstallGateway {
  Future<InstallSession> status();
  Future<void> saveProgress(InstallSession session);
  Future<List<InstallDevice>> discover({required String protocol});
  Future<void> identify(String entityId);
  Future<void> saveSettings(Map<String, dynamic> settings);
  Future<InstallCheck> check();
  Future<String> createBackup();
  Future<String> handover({required bool supportAllowed});
}

class InstallApiClient implements InstallGateway {
  InstallApiClient(
      {required this.baseUrl,
      required this.accessToken,
      http.Client? httpClient})
      : _http = httpClient ?? http.Client();
  final String Function() baseUrl;
  final String Function() accessToken;
  final http.Client _http;
  Uri _uri(String path) => Uri.parse('${baseUrl()}/api/aure/v1/install/$path');
  Map<String, String> get _headers => {
        'Authorization': 'Bearer ${accessToken()}',
        'Content-Type': 'application/json',
        'Accept': 'application/json'
      };

  @override
  Future<InstallSession> status() async =>
      InstallSession.fromJson(await _request('status', method: 'GET'));
  @override
  Future<void> saveProgress(InstallSession session) async {
    await _request('status', body: session.toJson());
  }

  @override
  Future<List<InstallDevice>> discover({required String protocol}) async {
    final json = await _request('discover', body: {
      'protocol': protocol,
      'seconds': protocol == 'zigbee' ? 240 : 0
    });
    return (json['devices'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => InstallDevice.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<void> identify(String entityId) async {
    await _request('identify', body: {'entity_id': entityId});
  }

  @override
  Future<void> saveSettings(Map<String, dynamic> settings) async {
    await _request('settings', body: settings);
  }

  @override
  Future<InstallCheck> check() async =>
      InstallCheck.fromJson(await _request('check', body: const {}));
  @override
  Future<String> createBackup() async =>
      (await _request('backup', body: const {}))['backup_id']?.toString() ?? '';
  @override
  Future<String> handover({required bool supportAllowed}) async {
    final json =
        await _request('handover', body: {'support_allowed': supportAllowed});
    final invitation = json['owner_invitation'];
    if (invitation is! String || invitation.isEmpty)
      throw const InstallApiException(
          'La casa no devolvió la invitación del dueño');
    return invitation;
  }

  Future<Map<String, dynamic>> _request(String path,
      {String method = 'POST', Map<String, dynamic>? body}) async {
    http.Response response;
    try {
      response = await (method == 'GET'
              ? _http.get(_uri(path), headers: _headers)
              : _http.post(_uri(path),
                  headers: _headers, body: jsonEncode(body ?? const {})))
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const InstallApiException('La caja no responde');
    }
    Map<String, dynamic> json = const {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) json = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (response.statusCode < 200 || response.statusCode >= 300)
      throw InstallApiException(
          (json['detail'] ?? json['message'] ?? 'Error ${response.statusCode}')
              .toString(),
          statusCode: response.statusCode);
    return json;
  }

  void close() => _http.close();
}
