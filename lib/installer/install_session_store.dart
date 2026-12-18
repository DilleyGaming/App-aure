import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'installer_models.dart';

abstract class InstallSessionStore {
  Future<InstallSession?> read();
  Future<void> write(InstallSession session);
  Future<String?> readToken();
  Future<void> writeToken(String token);
  Future<void> clear();
}

class SecureInstallSessionStore implements InstallSessionStore {
  const SecureInstallSessionStore(
      [this.storage = const FlutterSecureStorage()]);
  final FlutterSecureStorage storage;
  static const _sessionKey = 'installer.phase1.session';
  static const _tokenKey = 'installer.phase1.access_token';

  @override
  Future<InstallSession?> read() async {
    final value = await storage.read(key: _sessionKey);
    if (value == null) return null;
    try {
      return InstallSession.fromJson(
          Map<String, dynamic>.from(jsonDecode(value) as Map));
    } catch (_) {
      await clear();
      return null;
    }
  }

  @override
  Future<void> write(InstallSession session) =>
      storage.write(key: _sessionKey, value: jsonEncode(session.toJson()));
  @override
  Future<String?> readToken() => storage.read(key: _tokenKey);
  @override
  Future<void> writeToken(String token) =>
      storage.write(key: _tokenKey, value: token);
  @override
  Future<void> clear() async {
    await storage.delete(key: _sessionKey);
    await storage.delete(key: _tokenKey);
  }
}

class MemoryInstallSessionStore implements InstallSessionStore {
  InstallSession? session;
  String? token;
  @override
  Future<InstallSession?> read() async => session;
  @override
  Future<String?> readToken() async => token;
  @override
  Future<void> write(InstallSession value) async {
    session = value;
  }

  @override
  Future<void> writeToken(String value) async {
    token = value;
  }

  @override
  Future<void> clear() async {
    session = null;
    token = null;
  }
}
