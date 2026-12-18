import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_application_1/installer/install_api_client.dart';
import 'package:flutter_application_1/installer/install_session_store.dart';
import 'package:flutter_application_1/installer/installer_controller.dart';
import 'package:flutter_application_1/installer/installer_flow.dart';
import 'package:flutter_application_1/installer/installer_models.dart';

class WidgetGateway implements InstallGateway {
  @override
  Future<InstallSession> status() async => throw UnimplementedError();
  @override
  Future<void> saveProgress(InstallSession session) async {}
  @override
  Future<List<InstallDevice>> discover({required String protocol}) async => [];
  @override
  Future<void> identify(String entityId) async {}
  @override
  Future<void> saveSettings(Map<String, dynamic> settings) async {}
  @override
  Future<InstallCheck> check() async => const InstallCheck(
      freshBackup: true, automaticBackups: true, alarmTested: false);
  @override
  Future<String> createBackup() async => 'backup';
  @override
  Future<String> handover({required bool supportAllowed}) async => 'owner';
}

void main() {
  testWidgets('P12 muestra cinco bloqueos y alarma informativa',
      (tester) async {
    final controller = InstallerController(
        store: MemoryInstallSessionStore(), gateway: WidgetGateway())
      ..session = const InstallSession(
          id: 'box_123', baseUrl: 'https://casa.test', step: InstallStep.check)
      ..finalCheck = const InstallCheck(
          freshBackup: true, automaticBackups: true, alarmTested: false);
    final home = HaHome(['https://casa.test'], 'token');
    await tester.pumpWidget(
        MaterialApp(home: InstallerWizard(home: home, controller: controller)));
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
