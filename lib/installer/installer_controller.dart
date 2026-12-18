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
  String? ownerInvitation; // Memory-only: never part of InstallSession.
  bool busy = false;
  String? error;

  bool get canResume => session != null;

  Future<void> resume() async {
    await _run(() async {
      final local = await store.read();
      InstallSession? remote;
      try {
        remote = await gateway.status();
      } catch (_) {
        // Offline resume intentionally falls back to secure local state.
      }
      session = _merge(local, remote);
      if (session != null) await store.write(session!);
    });
  }

  InstallSession? _merge(InstallSession? local, InstallSession? remote) {
    if (local == null) return remote;
    if (remote == null) return local;
    if (local.id != remote.id) return remote;
    return remote.revision >= local.revision ? remote : local;
  }

  Future<void> start({
    required String id,
    required Uri baseUrl,
    required String token,
  }) async {
    await store.writeToken(token);
    session = InstallSession(
      id: id,
      baseUrl: baseUrl.toString(),
      updatedAt: DateTime.now().toUtc(),
    );
    await store.write(session!);
    notifyListeners();
  }

  Future<void> setHome({
    required String name,
    required String country,
    required String language,
    required HomeKind kind,
    required String location,
    required InstallConfirmation confirm,
  }) async {
    final candidate = _required().copyWith(
      homeName: name.trim(),
      country: country,
      language: language,
      kind: kind,
      location: location.trim(),
    );
    await gateway.saveSettings({
      'home_name': candidate.homeName,
      'country': country,
      'language': language,
      'kind': kind.name,
      'location': candidate.location,
    }, confirm);
    await _completeFrom(candidate, InstallStep.home, confirm);
  }

  Future<void> setRooms(
      List<InstallRoom> rooms, InstallConfirmation confirm) async {
    await gateway.saveSettings({
      'rooms': rooms.map((room) => room.toJson()).toList(),
    }, confirm, kind: 'rooms');
    await _persist(_required().copyWith(rooms: rooms), confirm);
  }

  Future<void> configureDevice(
      InstallDevice device, InstallConfirmation confirm) async {
    await gateway.saveSettings({
      'entity_id': device.id,
      'name': device.name,
      'room': device.room,
      'aliases': device.aliases,
      'classification': device.kind,
    }, confirm, kind: 'device');
    updateDevice(device.copyWith(applied: true));
  }

  Future<void> discover(String protocol, InstallConfirmation confirm) =>
      _run(() async {
        devices = await gateway.discover(protocol: protocol, confirm: confirm);
      });

  Future<void> identify(String id, InstallConfirmation confirm) =>
      _run(() => gateway.identify(id, confirm));

  void updateDevice(InstallDevice device) {
    devices = [
      for (final current in devices)
        if (current.id == device.id) device else current,
    ];
    notifyListeners();
  }

  Future<void> complete(InstallStep step, InstallConfirmation confirm) async {
    await _completeFrom(_required(), step, confirm);
    notifyListeners();
  }

  Future<void> _completeFrom(InstallSession current, InstallStep step,
      InstallConfirmation confirm) async {
    final candidate = current.copyWith(
      completed: {...current.completed, step},
      pending: {...current.pending}..remove(step),
      step: _next(step),
      updatedAt: DateTime.now().toUtc(),
    );
    await _persist(candidate, confirm);
  }

  Future<void> skip(InstallStep step, InstallConfirmation confirm) async {
    final current = _required();
    await _persist(
      current.copyWith(
        pending: {...current.pending, step},
        step: _next(step),
        updatedAt: DateTime.now().toUtc(),
      ),
      confirm,
    );
    notifyListeners();
  }

  Future<void> goTo(InstallStep step, InstallConfirmation confirm) async {
    await _persist(
      _required().copyWith(
        step: step,
        updatedAt: DateTime.now().toUtc(),
      ),
      confirm,
    );
    notifyListeners();
  }

  InstallStep _next(InstallStep step) {
    final index = InstallStep.values.indexOf(step);
    return index == InstallStep.values.length - 1
        ? step
        : InstallStep.values[index + 1];
  }

  Future<void> runCheck(InstallConfirmation confirm) => _run(() async {
        finalCheck = await gateway.check(confirm);
      });

  Future<void> backupAndRecheck(InstallConfirmation confirm) => _run(() async {
        await gateway.createBackup(confirm);
        finalCheck = await gateway.check(confirm);
      });

  Future<void> handover(InstallConfirmation confirm) async {
    if (finalCheck?.canHandover != true) {
      throw const InstallApiException('La casa todavía tiene bloqueos');
    }
    await _run(() async {
      final invitation = await gateway.handover(confirm: confirm);
      await store.clear();
      session = null;
      ownerInvitation = invitation;
    });
  }

  Future<void> _persist(
      InstallSession candidate, InstallConfirmation confirm) async {
    try {
      final saved = await gateway.saveProgress(candidate, confirm);
      session = saved;
      await store.write(saved);
    } on InstallApiException catch (exception) {
      if (exception.code == 'progress_conflict') {
        final remote = await gateway.status();
        session = remote;
        await store.write(remote);
      }
      rethrow;
    }
  }

  InstallSession _required() {
    final current = session;
    if (current == null) throw StateError('No hay instalación activa');
    return current;
  }

  Future<void> _run(Future<void> Function() action) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } catch (exception) {
      error = exception.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
