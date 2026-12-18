import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'box_qr_parser.dart';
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
  Future<String> bootstrap(
      {required String boxId,
      required String claimCode,
      required String identity,
      required String pin});
  Future<InstallSession> status();
  Future<InstallSession> saveProgress(
      InstallSession session, InstallConfirmation confirm);
  Future<List<InstallDevice>> discover(
      {required String protocol, required InstallConfirmation confirm});
  Future<void> identify(String entityId, InstallConfirmation confirm);
  Future<void> saveSettings(
      Map<String, dynamic> settings, InstallConfirmation confirm,
      {String kind = 'settings'});
  Future<InstallCheck> check(InstallConfirmation confirm);
  Future<String> createBackup(InstallConfirmation confirm);
  Future<OwnerInvitation> handover(
      {required InstallConfirmation confirm, bool replace = false});
  Future<void> revokeHandover(InstallConfirmation confirm) async =>
      throw UnimplementedError();
  Future<List<InstallOperationRecord>> history() async => const [];
  Future<void> undo(
          InstallOperationRecord record, InstallConfirmation confirm) async =>
      throw UnimplementedError();
  Future<void> assignMicrophone(
          String entityId, String roomId, InstallConfirmation confirm) async =>
      throw UnimplementedError();
  Future<bool> testVoice(String roomId, InstallConfirmation confirm) async =>
      false;
  Future<void> claimOwner(
          {required String invitationToken,
          required String username,
          required String password}) async =>
      throw UnimplementedError();
}

class InstallApiClient implements InstallGateway {
  InstallApiClient({
    required this.baseUrl,
    required this.accessToken,
    this.fingerprint = '',
    http.Client? httpClient,
  })  : _injectedTransport = httpClient != null,
        _http = httpClient ?? _pinnedClient(fingerprint);

  final String Function() baseUrl;
  final String Function() accessToken;
  final String fingerprint;
  final bool _injectedTransport;
  final http.Client _http;

  static http.Client _pinnedClient(String rawPin) {
    final pin = normalizeFingerprint(rawPin);
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(pin)) {
      throw const InstallApiException('Falta la huella TLS de la caja');
    }
    // No ambient/public roots: the exact QR-pinned leaf is the sole trust anchor.
    final io = HttpClient(context: SecurityContext(withTrustedRoots: false));
    io.badCertificateCallback = (certificate, host, port) {
      final actual = sha256.convert(certificate.der).toString();
      return actual == pin;
    };
    io.connectionTimeout = const Duration(seconds: 20);
    return IOClient(io);
  }

  Uri _uri(String endpoint) {
    final base = Uri.tryParse(baseUrl());
    if (base == null ||
        (!_injectedTransport && !isTrustedBoxOrigin(base)) ||
        base.scheme != 'https' ||
        !base.hasAuthority ||
        base.userInfo.isNotEmpty ||
        base.query.isNotEmpty ||
        base.fragment.isNotEmpty) {
      throw const InstallApiException('Dirección de caja no segura');
    }
    // The service is mounted at this exact canonical root; base paths are never inherited.
    return base.replace(
        path: '/api/aure/v1/install/$endpoint', query: null, fragment: null);
  }

  Map<String, String> _headers({bool auth = true}) => {
        if (auth) 'Authorization': 'Bearer ${accessToken()}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  @override
  Future<String> bootstrap(
      {required String boxId,
      required String claimCode,
      required String identity,
      required String pin}) async {
    final json = await _request('bootstrap',
        body: {
          'box_id': boxId,
          'claim_code': claimCode,
          'identity': identity,
          'pin': pin,
        },
        auth: false);
    final token = json['session_token']?.toString() ?? '';
    if (token.isEmpty)
      throw const InstallApiException('La caja no devolvió una sesión');
    return token;
  }

  @override
  Future<InstallSession> status() async =>
      InstallSession.fromJson(await _request('status', method: 'GET'));

  Future<Map<String, dynamic>> _mutate(String endpoint, String kind,
      Map<String, dynamic> payload, InstallConfirmation confirm,
      {Duration? timeout}) async {
    final key = '${DateTime.now().microsecondsSinceEpoch}-$kind';
    final prepared = PreparedInstallOperation.fromJson(await _request(endpoint,
        body: {'action': 'prepare', 'kind': kind, 'payload': payload},
        idempotencyKey: key,
        timeout: timeout));
    if (!await confirm(prepared))
      throw const InstallApiException('Operación cancelada', code: 'cancelled');
    final applied = await _request(endpoint,
        body: {
          'action': 'confirm',
          'operation_id': prepared.id,
          'confirmation_token': prepared.confirmationToken,
        },
        idempotencyKey: key,
        timeout: timeout);
    return applied['result'] is Map
        ? Map<String, dynamic>.from(applied['result'] as Map)
        : applied;
  }

  @override
  Future<InstallSession> saveProgress(
      InstallSession session, InstallConfirmation confirm) async {
    await _mutate(
        'settings',
        'progress',
        {
          'document': session.toProgressDocument(),
          'revision': session.revision,
        },
        confirm);
    // Never infer a revision locally: canonical status is authoritative after every write.
    return status();
  }

  @override
  Future<List<InstallDevice>> discover(
      {required String protocol, required InstallConfirmation confirm}) async {
    final json = await _mutate(
        'discover',
        'discover',
        {'protocol': protocol, 'seconds': protocol == 'zigbee' ? 240 : 0},
        confirm,
        timeout: const Duration(seconds: 260));
    return (json['devices'] as List? ?? const [])
        .whereType<Map>()
        .map((v) => InstallDevice.fromJson(Map<String, dynamic>.from(v)))
        .toList();
  }

  @override
  Future<void> identify(String entityId, InstallConfirmation confirm) async =>
      _mutate('identify', 'identify',
          {'entity_id': entityId, 'max_seconds': 10}, confirm);
  @override
  Future<void> saveSettings(
          Map<String, dynamic> settings, InstallConfirmation confirm,
          {String kind = 'settings'}) async =>
      _mutate('settings', kind, settings, confirm);
  @override
  Future<InstallCheck> check(InstallConfirmation confirm) async =>
      InstallCheck.fromJson(await _mutate(
          'check', 'finalization_check', const {}, confirm,
          timeout: const Duration(seconds: 90)));
  @override
  Future<String> createBackup(InstallConfirmation confirm) async =>
      (await _mutate('check', 'backup_create', const {}, confirm,
              timeout: const Duration(seconds: 150)))['backup_id']
          ?.toString() ??
      '';

  @override
  Future<OwnerInvitation> handover(
      {required InstallConfirmation confirm, bool replace = false}) async {
    final json = await _mutate(
        'handover',
        replace ? 'owner_invitation_replace' : 'owner_invitation_create',
        {'support_allowed': false},
        confirm);
    final value = json['owner_invitation'];
    final invitation = value is Map
        ? OwnerInvitation.fromJson(Map<String, dynamic>.from(value))
        : parseOwnerInvitation(value?.toString() ?? '');
    if (invitation.token.isEmpty)
      throw const InstallApiException(
          'La casa no devolvió la invitación del dueño');
    return invitation;
  }

  @override
  Future<void> revokeHandover(InstallConfirmation confirm) async =>
      _mutate('handover', 'owner_invitation_revoke', const {}, confirm);

  @override
  Future<List<InstallOperationRecord>> history() async {
    final json = await _request('operations', method: 'GET');
    return (json['operations'] as List? ?? const [])
        .whereType<Map>()
        .map((v) =>
            InstallOperationRecord.fromJson(Map<String, dynamic>.from(v)))
        .toList();
  }

  @override
  Future<void> undo(
      InstallOperationRecord record, InstallConfirmation confirm) async {
    if (!record.undoable || record.undoReceipt == null)
      throw const InstallApiException('Esta operación no se puede deshacer');
    await _mutate(
        'operations/undo',
        'undo',
        {
          'operation_id': record.id,
          'undo_receipt': record.undoReceipt,
        },
        confirm);
  }

  @override
  Future<void> assignMicrophone(
          String entityId, String roomId, InstallConfirmation confirm) async =>
      _mutate('settings', 'microphone_assign',
          {'entity_id': entityId, 'room_id': roomId}, confirm);
  @override
  Future<bool> testVoice(String roomId, InstallConfirmation confirm) async =>
      (await _mutate('voice/test', 'voice_test', {'room_id': roomId}, confirm,
          timeout: const Duration(seconds: 90)))['passed'] ==
      true;

  @override
  Future<void> claimOwner(
      {required String invitationToken,
      required String username,
      required String password}) async {
    // Credentials are encoded directly into one request and never retained on this object/store.
    await _request('owner/claim',
        auth: false,
        body: {
          'invitation_token': invitationToken,
          'username': username,
          'password': password,
        },
        timeout: const Duration(seconds: 90));
  }

  Duration _timeoutFor(String path) {
    if (path == 'discover') return const Duration(seconds: 260);
    if (path == 'check' || path == 'voice/test')
      return const Duration(seconds: 90);
    return const Duration(seconds: 20);
  }

  Future<Map<String, dynamic>> _request(String path,
      {String method = 'POST',
      Map<String, dynamic>? body,
      bool auth = true,
      String? idempotencyKey,
      Duration? timeout}) async {
    final request = http.Request(method, _uri(path))
      ..followRedirects = false
      ..maxRedirects = 0
      ..headers.addAll(_headers(auth: auth));
    if (method != 'GET') request.body = jsonEncode(body ?? const {});
    if (idempotencyKey != null)
      request.headers['Idempotency-Key'] = idempotencyKey;
    http.StreamedResponse streamed;
    try {
      streamed =
          await _http.send(request).timeout(timeout ?? _timeoutFor(path));
    } on TimeoutException {
      throw const InstallApiException('La caja no responde');
    } on HandshakeException {
      throw const InstallApiException('La huella TLS de la caja no coincide');
    }
    final response = await http.Response.fromStream(streamed);
    Map<String, dynamic> json = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) json = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (response.isRedirect ||
        (response.statusCode >= 300 && response.statusCode < 400))
      throw const InstallApiException('Redirección rechazada por seguridad');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = json['error']?.toString();
      throw InstallApiException(_errorMessage(code, response.statusCode),
          statusCode: response.statusCode, code: code);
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
        'pin_mismatch' => 'La huella TLS de la caja no coincide.',
        _ => 'Error de la caja ($status)',
      };
  void close() => _http.close();
}
