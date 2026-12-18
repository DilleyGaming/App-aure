import 'package:flutter/foundation.dart';
import 'install_api_client.dart';
import 'install_session_store.dart';
import 'installer_models.dart';

class InstallerController extends ChangeNotifier {
  InstallerController({required this.store, required this.gateway});
  final InstallSessionStore store;
  InstallGateway gateway;
  InstallSession? session;
  List<InstallDevice> devices = const [];
  InstallCheck? finalCheck;
  String? ownerInvitation; // Intentionally memory-only; never serialized.
  bool busy = false;
  String? error;

  bool get canResume => session != null;

  Future<void> resume() async {
    await _run(() async {
      final local = await store.read();
      InstallSession? remote;
      try {
        remote = await gateway.status();
      } catch (_) {}
      session = _newest(local, remote);
      if (session != null) await store.write(session!);
    });
  }

  InstallSession? _newest(InstallSession? a, InstallSession? b) {
    if (a == null) return b;
    if (b == null) return a;
    final at = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bt = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return bt.isAfter(at) ? b : a;
  }

  Future<void> start(
      {required String id, required Uri baseUrl, required String token}) async {
    await store.writeToken(token);
    session = InstallSession(
        id: id, baseUrl: baseUrl.toString(), updatedAt: DateTime.now().toUtc());
    await _persist();
    notifyListeners();
  }

  Future<void> setHome(
      {required String name,
      required String country,
      required String language,
      required HomeKind kind,
      required String location}) async {
    final s = _required().copyWith(
        homeName: name.trim(),
        country: country,
        language: language,
        kind: kind,
        location: location.trim());
    session = s;
    await gateway.saveSettings({
      'home_name': s.homeName,
      'country': country,
      'language': language,
      'kind': kind.name,
      'location': s.location
    });
    await complete(InstallStep.home);
  }

  Future<void> setRooms(List<InstallRoom> rooms) async {
    session = _required().copyWith(rooms: rooms);
    await _persist();
  }

  Future<void> discover(String protocol) async => _run(() async {
        devices = await gateway.discover(protocol: protocol);
      });
  Future<void> identify(String id) => _run(() => gateway.identify(id));

  void updateDevice(InstallDevice device) {
    devices = [
      for (final current in devices)
        if (current.id == device.id) device else current
    ];
    notifyListeners();
  }

  Future<void> complete(InstallStep step) async {
    final s = _required();
    final done = {...s.completed, step};
    final pending = {...s.pending}..remove(step);
    session = s.copyWith(
        completed: done,
        pending: pending,
        step: _next(step),
        updatedAt: DateTime.now().toUtc());
    await _persist();
    notifyListeners();
  }

  Future<void> skip(InstallStep step) async {
    final s = _required();
    session = s.copyWith(
        pending: {...s.pending, step},
        step: _next(step),
        updatedAt: DateTime.now().toUtc());
    await _persist();
    notifyListeners();
  }

  Future<void> goTo(InstallStep step) async {
    session =
        _required().copyWith(step: step, updatedAt: DateTime.now().toUtc());
    await _persist();
    notifyListeners();
  }

  InstallStep _next(InstallStep step) {
    final i = InstallStep.values.indexOf(step);
    return i == InstallStep.values.length - 1
        ? step
        : InstallStep.values[i + 1];
  }

  Future<void> runCheck() async => _run(() async {
        finalCheck = await gateway.check();
      });
  Future<void> backupAndRecheck() async => _run(() async {
        await gateway.createBackup();
        finalCheck = await gateway.check();
      });

  Future<void> handover({required bool supportAllowed}) async {
    if (finalCheck?.canHandover != true)
      throw const InstallApiException('La casa todavía tiene bloqueos');
    await _run(() async {
      final invitation = await gateway.handover(supportAllowed: supportAllowed);
      await store
          .clear(); // Installer access and resumable state expire at handover.
      session = null;
      ownerInvitation = invitation;
    });
  }

  Future<void> _persist() async {
    final s = _required().copyWith(updatedAt: DateTime.now().toUtc());
    session = s;
    await store.write(s);
    await gateway.saveProgress(s);
  }

  InstallSession _required() {
    final value = session;
    if (value == null) throw StateError('No hay instalación activa');
    return value;
  }

  Future<void> _run(Future<void> Function() action) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
