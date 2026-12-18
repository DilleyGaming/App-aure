import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/installer/installer_models.dart';

void main() {
  test('la entrega tiene exactamente cinco clases de bloqueo', () {
    expect(InstallBlocker.values, hasLength(5));
    const failed = InstallCheck(
        unavailableDevices: 1,
        unassignedDevices: 1,
        unassignedMicrophones: 1,
        activeLoops: 1,
        freshBackup: false,
        alarmTested: false,
        automaticBackups: false);
    expect(failed.blockers, containsAll(InstallBlocker.values));
    expect(failed.canHandover, isFalse);
  });
  test('la alarma es informativa y no bloquea la entrega', () {
    const check = InstallCheck(
        freshBackup: true, automaticBackups: true, alarmTested: false);
    expect(check.blockers, isEmpty);
    expect(check.canHandover, isTrue);
  });
  test('sesión serializa progreso pero no contiene invitación del dueño', () {
    final session = InstallSession(
        id: 'box_123',
        baseUrl: 'https://casa.test',
        step: InstallStep.rooms,
        completed: const {InstallStep.connect, InstallStep.home});
    final json = session.toJson();
    expect(json.toString(), isNot(contains('invitation')));
    expect(InstallSession.fromJson(json).completed, contains(InstallStep.home));
  });
}
