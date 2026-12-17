import 'dart:convert';

import 'package:http/http.dart' as http;

/// Acción administrativa que el backend validará y preparará antes de aplicarla.
class HomeAdminAction {
  const HomeAdminAction(this.type, [this.values = const {}]);

  final String type;
  final Map<String, dynamic> values;

  Map<String, dynamic> toJson() => {'type': type, ...values};

  factory HomeAdminAction.renameDevice(String entityId, String name) =>
      HomeAdminAction('rename_device', {'entity_id': entityId, 'name': name});
  factory HomeAdminAction.moveDevice(String entityId, String area) =>
      HomeAdminAction('move_device', {'entity_id': entityId, 'area': area});
  factory HomeAdminAction.createArea(String name) =>
      HomeAdminAction('create_area', {'name': name});
  factory HomeAdminAction.renameArea(String area, String name) =>
      HomeAdminAction('rename_area', {'area': area, 'name': name});
  factory HomeAdminAction.deleteArea(String area) =>
      HomeAdminAction('delete_area', {'area': area});

  /// Compatible con el contrato ampliado de alias. Los alias se reemplazan como
  /// conjunto para que quitar uno también requiera prepare → confirm.
  factory HomeAdminAction.setAliases(String entityId, List<String> aliases) =>
      HomeAdminAction(
          'set_aliases', {'entity_id': entityId, 'aliases': aliases});
}

class HomeAdminPrepared {
  const HomeAdminPrepared(
      {required this.message, required this.confirmationToken});

  final String message;
  final String confirmationToken;

  factory HomeAdminPrepared.fromJson(Map<String, dynamic> json) {
    final message = json['message'];
    final token = json['confirmation_token'];
    if (json['status'] != 'confirmation_required' ||
        message is! String ||
        token is! String ||
        token.isEmpty) {
      throw const FormatException('Respuesta de confirmación no válida');
    }
    return HomeAdminPrepared(message: message, confirmationToken: token);
  }
}

class HomeAdminApplied {
  const HomeAdminApplied({required this.status, this.message});

  final String status;
  final String? message;
  bool get changed => status == 'applied' || status == 'undone';

  factory HomeAdminApplied.fromJson(Map<String, dynamic> json) =>
      HomeAdminApplied(
        status: json['status']?.toString() ?? '',
        message: json['message']?.toString(),
      );
}

class HomeAdminException implements Exception {
  const HomeAdminException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

/// Cliente del proxy de Home Assistant para el adaptador de Auré.
///
/// El APK solo envía el token del usuario HA actual. El secreto Bearer del
/// adaptador se inyecta en el proxy del servidor y nunca se compila en la app.
/// El proxy debe publicar `/api/aure/v1/home/admin/*`, validar el token HA y
/// trasladarlo como `X-Home-Assistant-Token` al adaptador.
class HomeAdminClient {
  HomeAdminClient({
    required this.baseUrl,
    required this.homeAssistantToken,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String Function() baseUrl;
  final String Function() homeAssistantToken;
  final http.Client _http;

  Uri _uri(String path) =>
      Uri.parse('${baseUrl()}/api/aure/v1/home/admin/$path');
  Map<String, String> get _headers => {
        'Authorization': 'Bearer ${homeAssistantToken()}',
        'Content-Type': 'application/json',
      };

  Future<HomeAdminPrepared> prepare(HomeAdminAction action) async {
    final json = await _request('prepare', {'action': action.toJson()});
    return HomeAdminPrepared.fromJson(json);
  }

  Future<HomeAdminPrepared> prepareUndo() async {
    final json = await _request('undo', const {});
    return HomeAdminPrepared.fromJson(json);
  }

  Future<HomeAdminApplied> confirm(String confirmationToken) async {
    final json =
        await _request('confirm', {'confirmation_token': confirmationToken});
    final result = HomeAdminApplied.fromJson(json);
    if (!result.changed)
      throw HomeAdminException(result.message ?? 'El cambio no se ha aplicado');
    return result;
  }

  Future<Map<String, dynamic>> _request(
      String path, Map<String, dynamic> body) async {
    final response = await _http
        .post(_uri(path), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 12));
    Map<String, dynamic> json = const {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) json = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message =
          json['detail'] ?? json['message'] ?? 'Error ${response.statusCode}';
      throw HomeAdminException(message.toString(),
          statusCode: response.statusCode);
    }
    return json;
  }

  void close() => _http.close();
}
