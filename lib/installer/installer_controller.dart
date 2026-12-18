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
  OwnerInvitation? ownerInvitation; // Raw one-use token remains memory-only.
  List<InstallOperationRecord> operations = const [];
  bool busy = false;
  String? error;
  bool get canResume => session != null;

  Future<void> resume() => _run(() async {
        final local = await store.read();
        InstallSession? remote;
        try {
          remote = await gateway.status();
        } catch (_) {}
        session = _merge(local, remote);
        if (session != null) {
          devices = session!.devices;
          finalCheck = session!.check;
          await store.write(session!);
        }
        if (session?.ownerClaimed == true) await _finishClaimedHandover();
      });
  InstallSession? _merge(InstallSession? local, InstallSession? remote) {
    if (local == null) return remote;
    if (remote == null) return local;
    if (local.id != remote.id) return remote;
    return remote.revision >= local.revision ? remote : local;
  }

  Future<void> start(
      {required String id,
      required Uri baseUrl,
      required String fingerprint,
      required String token}) async {
    final connection = InstallConnection(
        baseUrl: baseUrl.toString(), boxId: id, fingerprint: fingerprint);
    await store.writeConnection(connection);
    await store.writeToken(token);
    // Bootstrap is immediately followed by canonical status; revision is never guessed as zero.
    final remote = await gateway.status();
    if (remote.id.isNotEmpty && remote.id != id)
      throw const InstallApiException('La caja no coincide con el QR');
    session = remote.id.isEmpty ? InstallSession(id: id) : remote;
    devices = session!.devices;
    finalCheck = session!.check;
    await store.write(session!);
    notifyListeners();
  }

  Future<void> _adoptStatus() async {
    final remote = await gateway.status();
    session = remote;
    devices = remote.devices;
    finalCheck = remote.check ?? finalCheck;
    await store.write(remote);
    if (remote.ownerClaimed) await _finishClaimedHandover();
  }

  Future<void> _finishClaimedHandover() async {
    ownerInvitation = null;
    session = null;
    devices = const [];
    finalCheck = null;
    await store.clear();
  }

  Future<void> setHome(
      {required String name,
      required String country,
      required String language,
      required HomeKind kind,
      required String location,
      required InstallConfirmation confirm}) async {
    final current = _required();
    final candidate = current.copyWith(
        homeName: normalizeInstallText(name),
        country: country,
        language: language,
        kind: kind,
        location: normalizeInstallText(location));
    await gateway.saveSettings({
      'home_name': candidate.homeName,
      'country': country,
      'language': language,
      'kind': kind.name,
      'location': candidate.location
    }, confirm, kind: 'home_settings');
    await _adoptStatus();
    await _completeFrom(
        _required().copyWith(
            homeName: candidate.homeName,
            country: country,
            language: language,
            kind: kind,
            location: candidate.location),
        InstallStep.home,
        confirm);
  }

  Future<void> setRooms(
      List<InstallRoom> requested, InstallConfirmation confirm) async {
    final normalized = requested.map((r) => r.normalized()).toList();
    final existing = _required().rooms;
    final oldById = {
      for (final r in existing)
        if (r.id != null) r.id!: r
    };
    final newIds = {
      for (final r in normalized)
        if (r.id != null) r.id
    };
    for (final old
        in existing.where((r) => r.id != null && !newIds.contains(r.id))) {
      await gateway
          .saveSettings({'area_id': old.id}, confirm, kind: 'area_delete');
      await _adoptStatus();
    }
    for (final room in normalized) {
      if (room.id == null) {
        await gateway.saveSettings(
            {'name': room.name, 'aliases': room.aliases}, confirm,
            kind: 'area_create');
      } else {
        final old = oldById[room.id];
        if (old == null || old.name != room.name)
          await gateway.saveSettings(
              {'area_id': room.id, 'name': room.name}, confirm,
              kind: 'area_rename');
        if (old == null || !listEquals(old.aliases, room.aliases))
          await gateway.saveSettings(
              {'area_id': room.id, 'aliases': room.aliases}, confirm,
              kind: 'area_aliases');
      }
      await _adoptStatus();
    }
    await _persist(_required().copyWith(rooms: normalized), confirm);
  }

  Future<void> configureDevice(
      InstallDevice device, InstallConfirmation confirm) async {
    await gateway.saveSettings({
      'entity_id': device.id,
      'name': normalizeInstallText(device.name),
      'room': device.room,
      'aliases': normalizeAliases(device.aliases),
      'classification': device.kind
    }, confirm, kind: 'entity_configure');
    await _adoptStatus();
    updateDevice(device.copyWith(applied: true));
  }

  Future<void> deleteDevice(
      InstallDevice device, InstallConfirmation confirm) async {
    await gateway
        .saveSettings({'entity_id': device.id}, confirm, kind: 'entity_delete');
    await _adoptStatus();
  }

  Future<void> discover(String protocol, InstallConfirmation confirm) =>
      _run(() async {
        devices = await gateway.discover(protocol: protocol, confirm: confirm);
        await _adoptStatus();
      });
  Future<void> identify(String id, InstallConfirmation confirm) =>
      _run(() async {
        await gateway.identify(id, confirm);
        await _adoptStatus();
      });
  void updateDevice(InstallDevice device) {
    devices = [
      for (final d in devices)
        if (d.id == device.id) device else d
    ];
    notifyListeners();
  }

  Future<void> assignMicrophone(
          String entityId, String roomId, InstallConfirmation confirm) =>
      _run(() async {
        await gateway.assignMicrophone(entityId, roomId, confirm);
        await _adoptStatus();
      });
  Future<bool> testVoice(String roomId, InstallConfirmation confirm) async {
    var result = false;
    await _run(() async {
      result = await gateway.testVoice(roomId, confirm);
      await _adoptStatus();
    });
    return result;
  }

  bool get microphonesAssigned => devices
      .where((d) => d.isMicrophone)
      .every((d) => d.room != null && d.room!.isNotEmpty);

  Future<void> complete(InstallStep step, InstallConfirmation confirm) async {
    if (step == InstallStep.connect && !_required().diagnostics.requiredOk)
      throw const InstallApiException(
          'Corrige los diagnósticos obligatorios antes de continuar');
    if (step == InstallStep.voice && !microphonesAssigned)
      throw const InstallApiException(
          'Asigna todos los micrófonos a una estancia');
    await _completeFrom(_required(), step, confirm);
    notifyListeners();
  }

  Future<void> _completeFrom(InstallSession current, InstallStep step,
          InstallConfirmation confirm) =>
      _persist(
          current.copyWith(
              completed: {...current.completed, step},
              pending: {...current.pending}..remove(step),
              step: _next(step),
              updatedAt: DateTime.now().toUtc()),
          confirm);
  Future<void> skip(InstallStep step, InstallConfirmation confirm) async {
    final c = _required();
    await _persist(
        c.copyWith(pending: {...c.pending, step}, step: _next(step)), confirm);
    notifyListeners();
  }

  Future<void> goTo(InstallStep step, InstallConfirmation confirm) async {
    await _persist(_required().copyWith(step: step), confirm);
    notifyListeners();
  }

  InstallStep _next(InstallStep s) {
    final i = InstallStep.values.indexOf(s);
    return i == InstallStep.values.length - 1 ? s : InstallStep.values[i + 1];
  }

  Future<void> runCheck(InstallConfirmation confirm) => _run(() async {
        finalCheck = await gateway.check(confirm);
        await _adoptStatus();
        finalCheck = session?.check ?? finalCheck;
      });
  Future<void> backupAndRecheck(InstallConfirmation confirm) => _run(() async {
        await gateway.createBackup(confirm);
        await _adoptStatus();
        finalCheck = await gateway.check(confirm);
        await _adoptStatus();
        finalCheck = session?.check ?? finalCheck;
      });

  Future<void> loadHistory() => _run(() async {
        operations = await gateway.history();
      });
  Future<void> undo(
          InstallOperationRecord record, InstallConfirmation confirm) =>
      _run(() async {
        await gateway.undo(record, confirm);
        await _adoptStatus();
        operations = await gateway.history();
      });

  Future<void> handover(InstallConfirmation confirm,
      {bool replace = false}) async {
    if (finalCheck?.canHandover != true)
      throw const InstallApiException('La casa todavía tiene bloqueos');
    await _run(() async {
      ownerInvitation =
          await gateway.handover(confirm: confirm, replace: replace);
      await _adoptStatus();
      // Session/token intentionally survive while invitation is pending.
      if (session != null) {
        session = session!.copyWith(handoverPending: true);
        await store.write(session!);
      }
    });
  }

  Future<void> revokeHandover(InstallConfirmation confirm) => _run(() async {
        await gateway.revokeHandover(confirm);
        ownerInvitation = null;
        await _adoptStatus();
      });
  Future<void> refreshHandover() => _run(_adoptStatus);

  Future<void> _persist(
      InstallSession candidate, InstallConfirmation confirm) async {
    try {
      final saved = await gateway.saveProgress(candidate, confirm);
      session = saved;
      devices = saved.devices;
      finalCheck = saved.check ?? finalCheck;
      await store.write(saved);
    } on InstallApiException catch (e) {
      if (e.code == 'progress_conflict') await _adoptStatus();
      rethrow;
    }
  }

  InstallSession _required() {
    final s = session;
    if (s == null) throw StateError('No hay instalación activa');
    return s;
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
