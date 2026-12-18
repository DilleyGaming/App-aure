import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'installer_models.dart';

typedef InstallConfirmation = Future<bool> Function(
    PreparedInstallOperation operation);

class InstallApiException implements Exception {
  const InstallApiException(this.message, {this.statusCode, this.code});

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

abstract class InstallGateway {
  Future<String> bootstrap({
    required String boxId,
    required String claimCode,
    required String identity,
    required String pin,
  });
  Future<InstallSession> status();
  Future<InstallSession> saveProgress(
      InstallSession session, InstallConfirmation confirm);
  Future<List<InstallDevice>> discover({
    required String protocol,
    required InstallConfirmation confirm,
  });
  Future<void> identify(String entityId, InstallConfirmation confirm);
  Future<void> saveSettings(
    Map<String, dynamic> settings,
    InstallConfirmation confirm, {
    String kind = 'settings',
  });
  Future<InstallCheck> check(InstallConfirmation confirm);
  Future<String> createBackup(InstallConfirmation confirm);
  Future<String> handover({required InstallConfirmation confirm});
}

class InstallApiClient implements InstallGateway {
  InstallApiClient({
    required this.baseUrl,
    required this.accessToken,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String Function() baseUrl;
  final String Function() accessToken;
  final http.Client _http;

  Uri _uri(String path) {
    final base = Uri.parse(baseUrl());
    if (!base.hasAuthority ||
        base.userInfo.isNotEmpty ||
        base.query.isNotEmpty ||
        base.fragment.isNotEmpty) {
      throw const InstallApiException('Dirección de caja no segura');
    }
    final prefix = base.path.replaceAll(RegExp(r'/$'), '');
    return base.replace(
      path: '$prefix/api/aure/v1/install/$path',
      query: null,
      fragment: null,
    );
  }

  Map<String, String> _headers({bool auth = true}) => {
        if (auth) 'Authorization': 'Bearer ${accessToken()}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  @override
  Future<String> bootstrap({
    required String boxId,
    required String claimCode,
    required String identity,
    required String pin,
  }) async {
    final json = await _request(
      'bootstrap',
      body: {
        'box_id': boxId,
        'claim_code': claimCode,
        'identity': identity,
        'pin': pin,
      },
      auth: false,
    );
    final token = json['session_token']?.toString() ?? '';
    if (token.isEmpty) {
      throw const InstallApiException('La caja no devolvió una sesión');
    }
    return token;
  }

  @override
  Future<InstallSession> status() async =>
      InstallSession.fromJson(await _request('status', method: 'GET'));

  Future<Map<String, dynamic>> _mutate(
    String endpoint,
    String kind,
    Map<String, dynamic> payload,
    InstallConfirmation confirm,
  ) async {
    final prepared = PreparedInstallOperation.fromJson(await _request(
      endpoint,
      body: {'action': 'prepare', 'kind': kind, 'payload': payload},
      idempotencyKey: '${DateTime.now().microsecondsSinceEpoch}-$kind',
    ));
    if (!await confirm(prepared)) {
      throw const InstallApiException('Operación cancelada', code: 'cancelled');
    }
    final applied = await _request(
      endpoint,
      body: {
        'action': 'confirm',
        'operation_id': prepared.id,
        'confirmation_token': prepared.confirmationToken,
      },
    );
    return applied['result'] is Map
        ? Map<String, dynamic>.from(applied['result'] as Map)
        : <String, dynamic>{};
  }

  @override
  Future<InstallSession> saveProgress(
      InstallSession session, InstallConfirmation confirm) async {
    final result = await _mutate(
      'settings',
      'progress',
      {
        'document': session.toProgressDocument(),
        'revision': session.revision,
      },
      confirm,
    );
    return session.copyWith(
      revision: (result['revision'] as num?)?.toInt() ?? session.revision,
      updatedAt: _serverTimestamp(result['updated_at']) ?? session.updatedAt,
    );
  }

  @override
  Future<List<InstallDevice>> discover({
    required String protocol,
    required InstallConfirmation confirm,
  }) async {
    final json = await _mutate(
      'discover',
      'discover',
      {'protocol': protocol, 'seconds': protocol == 'zigbee' ? 240 : 0},
      confirm,
    );
    return (json['devices'] as List? ?? const [])
        .whereType<Map>()
        .map(
            (value) => InstallDevice.fromJson(Map<String, dynamic>.from(value)))
        .toList();
  }

  @override
  Future<void> identify(String entityId, InstallConfirmation confirm) async {
    await _mutate(
      'identify',
      'identify',
      {'entity_id': entityId, 'max_seconds': 10},
      confirm,
    );
  }

  @override
  Future<void> saveSettings(
    Map<String, dynamic> settings,
    InstallConfirmation confirm, {
    String kind = 'settings',
  }) async {
    await _mutate('settings', kind, settings, confirm);
  }

  @override
  Future<InstallCheck> check(InstallConfirmation confirm) async =>
      InstallCheck.fromJson(await _mutate('check', 'check', const {}, confirm));

  @override
  Future<String> createBackup(InstallConfirmation confirm) async =>
      (await _mutate('check', 'backup', const {}, confirm))['backup_id']
          ?.toString() ??
      '';

  @override
  Future<String> handover({required InstallConfirmation confirm}) async {
    final json = await _mutate(
      'handover',
      'handover',
      {'support_allowed': false},
      confirm,
    );
    final invitation = json['owner_invitation']?.toString() ?? '';
    if (invitation.isEmpty) {
      throw const InstallApiException(
          'La casa no devolvió la invitación del dueño');
    }
    return invitation;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'POST',
    Map<String, dynamic>? body,
    bool auth = true,
    String? idempotencyKey,
  }) async {
    final request = http.Request(method, _uri(path))
      ..followRedirects = false
      ..maxRedirects = 0
      ..headers.addAll(_headers(auth: auth));
    if (method != 'GET') request.body = jsonEncode(body ?? const {});
    if (idempotencyKey != null) {
      request.headers['Idempotency-Key'] = idempotencyKey;
    }

    http.StreamedResponse streamed;
    try {
      streamed = await _http.send(request).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const InstallApiException('La caja no responde');
    }
    final response = await http.Response.fromStream(streamed);
    Map<String, dynamic> json = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) json = Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Error responses are deliberately mapped to generic, non-secret messages.
    }
    if (response.isRedirect ||
        response.statusCode >= 300 && response.statusCode < 400) {
      throw const InstallApiException('Redirección rechazada por seguridad');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = json['error']?.toString();
      throw InstallApiException(
        _errorMessage(code, response.statusCode),
        statusCode: response.statusCode,
        code: code,
      );
    }
    return json;
  }

  String _errorMessage(String? code, int status) => switch (code) {
        'progress_conflict' =>
          'El progreso cambió en otro móvil. Vuelve a cargarlo.',
        'confirmation_expired' => 'La confirmación ha caducado.',
        'capability_unavailable' =>
          'Esta función no está disponible en esta caja.',
        'session_invalid' => 'La sesión de instalación ha caducado.',
        _ => 'Error de la caja ($status)',
      };

  void close() => _http.close();
}

DateTime? _serverTimestamp(dynamic value) {
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch((value * 1000).round(),
        isUtc: true);
  }
  return DateTime.tryParse(value?.toString() ?? '')?.toUtc();
}
