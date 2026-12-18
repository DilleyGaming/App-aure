import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/installer/install_api_client.dart';
import 'package:flutter_application_1/installer/install_session_store.dart';
import 'package:flutter_application_1/installer/installer_controller.dart';
import 'package:flutter_application_1/installer/installer_models.dart';

class FakeGateway implements InstallGateway {
  InstallSession remote = const InstallSession(
    id: 'box_123',
    baseUrl: 'https://casa.test',
    revision: 1,
  );

  @override
  Future<String> bootstrap({
    required String boxId,
    required String claimCode,
    required String identity,
    required String pin,
  }) async =>
      'scoped-session';

  @override
  Future<InstallSession> status() async => remote;

  @override
  Future<InstallSession> saveProgress(
      InstallSession session, InstallConfirmation confirm) async {
    remote = session.copyWith(revision: session.revision + 1);
    return remote;
  }

  @override
  Future<List<InstallDevice>> discover({
    required String protocol,
    required InstallConfirmation confirm,
  }) async =>
      [];

  @override
  Future<void> identify(String entityId, InstallConfirmation confirm) async {}

  @override
  Future<void> saveSettings(
    Map<String, dynamic> settings,
    InstallConfirmation confirm, {
    String kind = 'settings',
  }) async {}

  @override
  Future<InstallCheck> check(InstallConfirmation confirm) async =>
      const InstallCheck(
        freshBackup: true,
        backupVerified: true,
        automaticBackups: true,
      );

  @override
  Future<String> createBackup(InstallConfirmation confirm) async => 'backup';

  @override
  Future<String> handover({required InstallConfirmation confirm}) async =>
      'aure-owner://one-use';
}

Future<bool> approve(PreparedInstallOperation _) async => true;

void main() {
  test('retoma por revisión y limpia sesión al entregar', () async {
    final store = MemoryInstallSessionStore();
    final gateway = FakeGateway();
    store.session = const InstallSession(
      id: 'box_123',
      baseUrl: 'https://local',
      revision: 4,
    );
    gateway.remote = const InstallSession(
      id: 'box_123',
      baseUrl: 'https://remote',
      revision: 3,
    );
    final controller = InstallerController(store: store, gateway: gateway);

    await controller.resume();
    expect(controller.session!.baseUrl, 'https://local');

    controller.finalCheck = const InstallCheck(
      freshBackup: true,
      backupVerified: true,
      automaticBackups: true,
    );
    await controller.handover(approve);

    expect(store.session, isNull);
    expect(store.token, isNull);
    expect(controller.session, isNull);
    expect(controller.ownerInvitation, 'aure-owner://one-use');
  });

  test('start persiste solo el token de sesión scoped', () async {
    final store = MemoryInstallSessionStore();
    final controller =
        InstallerController(store: store, gateway: FakeGateway());

    await controller.start(
      id: 'box_123',
      baseUrl: Uri.parse('https://casa.test'),
      token: 'scoped-session',
    );

    expect(store.token, 'scoped-session');
    final persisted = store.session!.toJson().toString();
    expect(persisted, isNot(contains('claim')));
    expect(persisted, isNot(contains('pin')));
    expect(persisted, isNot(contains('scoped-session')));
  });

  test('sesión remota de otra caja reemplaza estado local', () async {
    final store = MemoryInstallSessionStore()
      ..session = const InstallSession(
        id: 'old_box',
        baseUrl: 'https://old.test',
        revision: 99,
      );
    final gateway = FakeGateway();
    final controller = InstallerController(store: store, gateway: gateway);

    await controller.resume();

    expect(controller.session!.id, 'box_123');
    expect(store.session!.id, 'box_123');
  });
}
