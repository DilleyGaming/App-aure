import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/actualizar.dart';

void main() {
  test('solo acepta el APK oficial por HTTPS', () {
    expect(
      Actualizar.urlApkSegura('https://github.com/DilleyGaming/App-aure/raw/apk/Aure.apk'),
      isTrue,
    );
    expect(Actualizar.urlApkSegura('http://github.com/DilleyGaming/App-aure/raw/apk/Aure.apk'), isFalse);
    expect(Actualizar.urlApkSegura('https://evil.example/Aure.apk'), isFalse);
    expect(Actualizar.urlApkSegura('https://github.com/otro/repo/raw/apk/Aure.apk'), isFalse);
    expect(
      Actualizar.urlApkSegura('https://user:pass@github.com/DilleyGaming/App-aure/raw/apk/Aure.apk'),
      isFalse,
    );
  });
}
