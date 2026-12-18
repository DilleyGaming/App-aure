import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/installer/installer_models.dart';

void main() {
  test('la entrega usa las cinco clases canónicas de bloqueo', () {
    expect(InstallBlocker.values, hasLength(5));
    const failed = InstallCheck(
      unresponsive: 1,
      unassigned: 1,
      micsUnassigned: 1,
      activeLoops: 1,
      freshBackup: false,
      backupVerified: false,
      automaticBackups: false,
    );
    expect(failed.blockers, containsAll(InstallBlocker.values));
    expect(failed.canHandover, isFalse);
  });

  test('la alarma es informativa y no bloquea la entrega', () {
    const check = InstallCheck(
      freshBackup: true,
      backupVerified: true,
      automaticBackups: true,
      alarmConfigured: false,
    );
    expect(check.blockers, isEmpty);
    expect(check.canHandover, isTrue);
  });

  test('parsea campos canónicos de check y alarma del servidor', () {
    final check = InstallCheck.fromJson({
      'unresponsive': 2,
      'unassigned': 3,
      'mics_unassigned': 4,
      'active_loops': 5,
      'fresh_backup': true,
      'backup_verified': true,
      'automatic_backups': true,
      'alarm': {'configured': false, 'message': 'Pendiente del dueño'},
    });
    expect(check.unresponsive, 2);
    expect(check.unassigned, 3);
    expect(check.micsUnassigned, 4);
    expect(check.activeLoops, 5);
    expect(check.alarmMessage, 'Pendiente del dueño');
  });

  test('sesión coincide con status: revisión y updated_at Unix', () {
    final session = InstallSession.fromJson({
      'id': 'box_123',
      'base_url': 'https://casa.test',
      'revision': 7,
      'updated_at': 1700000000.25,
      'step': 'rooms',
      'completed': ['connect', 'home'],
      'pending': [],
      'home_name': 'Casa',
      'country': 'ES',
      'language': 'es',
      'kind': 'apartment',
      'location': '',
      'rooms': [],
    });
    expect(session.revision, 7);
    expect(session.updatedAt,
        DateTime.fromMillisecondsSinceEpoch(1700000000250, isUtc: true));
    expect(session.toJson()['revision'], 7);
    expect(session.toJson()['updated_at'], 1700000000.25);
    expect(session.toProgressDocument(), isNot(contains('revision')));
    expect(session.toProgressDocument(), isNot(contains('updated_at')));
    expect(session.toJson().toString(), isNot(contains('invitation')));
  });
}
