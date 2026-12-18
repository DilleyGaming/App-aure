import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_application_1/installer/install_api_client.dart';
import 'package:flutter_application_1/installer/install_session_store.dart';
import 'package:flutter_application_1/installer/installer_controller.dart';
import 'package:flutter_application_1/installer/installer_flow.dart';
import 'package:flutter_application_1/installer/installer_models.dart';

class WidgetGateway extends InstallGateway {
  @override
  Future<String> bootstrap({
    required String boxId,
    required String claimCode,
    required String identity,
    required String pin,
  }) async =>
      'scoped-session';

  @override
  Future<InstallSession> status() async => throw UnimplementedError();

  @override
  Future<InstallSession> saveProgress(
          InstallSession session, InstallConfirmation confirm) async =>
      session;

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
          baseUrl: Uri.parse('https://casa.test'),
          boxId: 'box_123',
          token: 'owner');
}

void main() {
  testWidgets('P12 muestra cinco bloqueos y alarma informativa',
      (tester) async {
    final controller = InstallerController(
      store: MemoryInstallSessionStore(),
      gateway: WidgetGateway(),
    )
      ..session = const InstallSession(
        id: 'box_123',
        step: InstallStep.check,
      )
      ..finalCheck = const InstallCheck(
        freshBackup: true,
        backupVerified: true,
        automaticBackups: true,
        alarmConfigured: false,
        alarmMessage: 'Informativo',
      );
    final home = HaHome(['https://casa.test'], 'token');
    await tester.pumpWidget(
      MaterialApp(home: InstallerWizard(home: home, controller: controller)),
    );

    expect(find.text('Aparatos sin respuesta'), findsOneWidget);
    expect(find.text('Aparatos sin estancia'), findsOneWidget);
    expect(find.text('Micrófonos sin estancia'), findsOneWidget);
    expect(find.text('Bucles activos'), findsOneWidget);
    expect(find.text('Copia reciente y copias automáticas'), findsOneWidget);
    expect(find.text('Informativo'), findsOneWidget);

    home.dispose();
    controller.dispose();
  });
}
