import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/installer/install_api_client.dart';
import 'package:flutter_application_1/installer/install_session_store.dart';
import 'package:flutter_application_1/installer/installer_controller.dart';
import 'package:flutter_application_1/installer/installer_models.dart';

const fingerprint =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

class FakeGateway extends InstallGateway {
  InstallSession remote = const InstallSession(
    id: 'box_123',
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
  Future<OwnerInvitation> handover(
          {required InstallConfirmation confirm, bool replace = false}) async =>
      OwnerInvitation(
        version: 1,
        baseUrl: Uri.parse('https://aure.local'),
        boxId: 'box_123',
        token: 'one-use',
      );
}

Future<bool> approve(PreparedInstallOperation _) async => true;

void main() {
  test('retoma por revisión y conserva sesión mientras entrega al dueño',
      () async {
    final store = MemoryInstallSessionStore();
    final gateway = FakeGateway();
    store.session = const InstallSession(id: 'box_123', revision: 4);
    gateway.remote = const InstallSession(id: 'box_123', revision: 3);
    final controller = InstallerController(store: store, gateway: gateway);

    await controller.resume();
    expect(controller.session!.revision, 4);

    controller.finalCheck = const InstallCheck(
      freshBackup: true,
      backupVerified: true,
      automaticBackups: true,
    );
    await controller.handover(approve);

    expect(store.session, isNotNull);
    expect(controller.session!.handoverPending, isTrue);
    expect(controller.ownerInvitation!.token, 'one-use');

    gateway.remote = const InstallSession(
      id: 'box_123',
      revision: 5,
      handoverPending: true,
      ownerClaimed: true,
    );
    await controller.resume();
    expect(store.session, isNull);
    expect(store.token, isNull);
    expect(store.connection, isNull);
    expect(controller.session, isNull);
  });

  test('start persiste transporte de confianza separado del progreso',
      () async {
    final store = MemoryInstallSessionStore();
    final controller =
        InstallerController(store: store, gateway: FakeGateway());

    await controller.start(
      id: 'box_123',
      baseUrl: Uri.parse('https://aure.local'),
      fingerprint: fingerprint,
      token: 'scoped-session',
    );

    expect(store.token, 'scoped-session');
    expect(store.connection!.baseUrl, 'https://aure.local');
    expect(store.connection!.fingerprint, fingerprint);
    final persisted = store.session!.toJson().toString();
    expect(persisted, isNot(contains('base_url')));
    expect(persisted, isNot(contains('claim_code')));
    expect(persisted, isNot(contains('pin')));
    expect(persisted, isNot(contains('scoped-session')));
  });

  test('sesión remota de otra caja reemplaza estado local', () async {
    final store = MemoryInstallSessionStore()
      ..session = const InstallSession(id: 'old_box', revision: 99);
    final gateway = FakeGateway();
    final controller = InstallerController(store: store, gateway: gateway);

    await controller.resume();

    expect(controller.session!.id, 'box_123');
    expect(store.session!.id, 'box_123');
  });
}
