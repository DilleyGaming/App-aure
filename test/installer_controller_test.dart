import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/installer/install_api_client.dart';
import 'package:flutter_application_1/installer/install_session_store.dart';
import 'package:flutter_application_1/installer/installer_controller.dart';
import 'package:flutter_application_1/installer/installer_models.dart';

class FakeGateway implements InstallGateway {
  InstallSession remote =
      InstallSession(id: 'box_123', baseUrl: 'https://casa.test');
  @override
  Future<InstallSession> status() async => remote;
  @override
  Future<void> saveProgress(InstallSession session) async {
    remote = session;
  }

  @override
  Future<List<InstallDevice>> discover({required String protocol}) async => [];
  @override
  Future<void> identify(String entityId) async {}
  @override
  Future<void> saveSettings(Map<String, dynamic> settings) async {}
  @override
  Future<InstallCheck> check() async =>
      const InstallCheck(freshBackup: true, automaticBackups: true);
  @override
  Future<String> createBackup() async => 'backup';
  @override
  Future<String> handover({required bool supportAllowed}) async =>
      'aure-owner://one-use';
}

void main() {
  test('retoma el progreso más reciente y limpia sesión al entregar', () async {
    final store = MemoryInstallSessionStore();
    final gateway = FakeGateway();
    store.session = InstallSession(
        id: 'local', baseUrl: 'https://local', updatedAt: DateTime.utc(2026));
    gateway.remote = InstallSession(
        id: 'remote', baseUrl: 'https://remote', updatedAt: DateTime.utc(2025));
    final controller = InstallerController(store: store, gateway: gateway);
    await controller.resume();
    expect(controller.session!.id, 'local');
    controller.finalCheck =
        const InstallCheck(freshBackup: true, automaticBackups: true);
    await controller.handover(supportAllowed: false);
    expect(store.session, isNull);
    expect(store.token, isNull);
    expect(controller.session, isNull);
    expect(controller.ownerInvitation, 'aure-owner://one-use');
  });
}
