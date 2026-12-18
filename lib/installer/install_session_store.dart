import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'installer_models.dart';

abstract class InstallSessionStore {
  Future<InstallSession?> read();
  Future<void> write(InstallSession session);
  Future<InstallConnection?> readConnection();
  Future<void> writeConnection(InstallConnection connection);
  Future<String?> readToken();
  Future<void> writeToken(String token);
  Future<void> clear();
}

class SecureInstallSessionStore implements InstallSessionStore {
  const SecureInstallSessionStore(
      [this.storage = const FlutterSecureStorage()]);
  final FlutterSecureStorage storage;
  static const _sessionKey = 'installer.phase1.session';
  static const _connectionKey = 'installer.phase1.trusted_connection';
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
  Future<InstallConnection?> readConnection() async {
    final value = await storage.read(key: _connectionKey);
    if (value == null) return null;
    try {
      return InstallConnection.fromJson(
          Map<String, dynamic>.from(jsonDecode(value) as Map));
    } catch (_) {
      await clear();
      return null;
    }
  }

  @override
  Future<void> writeConnection(InstallConnection value) =>
      storage.write(key: _connectionKey, value: jsonEncode(value.toJson()));
  @override
  Future<String?> readToken() => storage.read(key: _tokenKey);
  @override
  Future<void> writeToken(String token) =>
      storage.write(key: _tokenKey, value: token);
  @override
  Future<void> clear() async {
    await storage.delete(key: _sessionKey);
    await storage.delete(key: _connectionKey);
    await storage.delete(key: _tokenKey);
  }
}

class MemoryInstallSessionStore implements InstallSessionStore {
  InstallSession? session;
  InstallConnection? connection;
  String? token;
  @override
  Future<InstallSession?> read() async => session;
  @override
  Future<InstallConnection?> readConnection() async => connection;
  @override
  Future<String?> readToken() async => token;
  @override
  Future<void> write(InstallSession value) async {
    session = value;
  }

  @override
  Future<void> writeConnection(InstallConnection value) async {
    connection = value;
  }

  @override
  Future<void> writeToken(String value) async {
    token = value;
  }

  @override
  Future<void> clear() async {
    session = null;
    connection = null;
    token = null;
  }
}
