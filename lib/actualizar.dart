import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/hoja.dart';

/// Avisa cuando hay una versión nueva de la app.
/// GitHub publica en esta dirección el número de la última versión y dónde descargarla.
/// (Cuando la web esté lista, se puede cambiar por https://aure.andrelia.es/app/version.json.)
class Actualizar {
  Actualizar._();

  /// Preview builds are compiled with this immutable flag and never contact or
  /// install from the production update channel.
  static const bool previewBuild =
      bool.fromEnvironment('AURE_INSTALLER_PREVIEW', defaultValue: false);
  static const _direccion = 'https://raw.githubusercontent.com/DilleyGaming/App-aure/apk/version.json';
  static bool _avisado = false;

  /// La app solo instala el APK publicado por el repositorio oficial. El
  /// manifiesto remoto no puede enviarla a otro dominio o ruta.
  static bool urlApkSegura(String valor) {
    final uri = Uri.tryParse(valor);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host == 'github.com' &&
        uri.userInfo.isEmpty &&
        uri.path == '/DilleyGaming/App-aure/raw/apk/Aure.apk' &&
        uri.query.isEmpty &&
        uri.fragment.isEmpty;
  }

  /// Comprueba si hay versión nueva y, si la hay, enseña el aviso (una vez por sesión).
  /// [forzar]: desde Ajustes, aunque ya se haya avisado. Devuelve 'nueva', 'ultima' o 'error'.
  static Future<String> comprobar(BuildContext context, {bool forzar = false}) async {
    if (previewBuild) return 'ultima';
    if (_avisado && !forzar) return 'nueva';
    try {
      if (!Platform.isAndroid) return 'ultima';
      final info = await PackageInfo.fromPlatform();
      final actual = int.tryParse(info.buildNumber) ?? 0;
      // Sin caché, para ver la última al momento.
      final res = await http
          .get(Uri.parse('$_direccion?t=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return 'error';
      final datos = jsonDecode(res.body) as Map<String, dynamic>;
      final ultima = (datos['build'] as num?)?.toInt() ?? 0;
      final url = datos['url'] as String?;
      if (ultima <= actual || url == null) return 'ultima';
      if (!urlApkSegura(url)) return 'error';
      _avisado = true;
      if (!context.mounted) return 'nueva';
      await _mostrar(context, (datos['nombre'] ?? '').toString(), url);
      return 'nueva';
    } catch (_) {
      // Sin internet o sin datos: no pasa nada, se mira la próxima vez.
      return 'error';
    }
  }

  /// "1.0.27" de la app instalada.
  static Future<String> versionInstalada() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return info.version;
    } catch (_) {
      return '';
    }
  }

  /// Descarga la versión nueva dentro de la app y abre el instalador de Android.
  /// Si algo falla, se descarga con el navegador como antes.
  static void _instalar(BuildContext context, String url) {
    if (!urlApkSegura(url)) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final progreso = ValueNotifier<int>(0);
    messenger?.showSnackBar(SnackBar(
      backgroundColor: AureColors.panel,
      duration: const Duration(minutes: 5),
      content: ValueListenableBuilder<int>(
        valueListenable: progreso,
        builder: (_, p, __) => Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: p > 0 ? p / 100 : null,
                color: AureColors.dorado,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(t('act.descargando', {'p': '$p'}), style: sans(14))),
          ],
        ),
      ),
    ));
    try {
      OtaUpdate().execute(url, destinationFilename: 'Aure.apk').listen(
        (evento) {
          final estado = evento.status.name;
          if (evento.status == OtaStatus.DOWNLOADING) {
            progreso.value = int.tryParse(evento.value ?? '') ?? progreso.value;
          } else if (estado.contains('ERROR') || estado.contains('CANCEL')) {
            // Sin permiso o error: el navegador como plan B.
            messenger?.hideCurrentSnackBar();
            launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
          } else {
            messenger?.hideCurrentSnackBar();
          }
        },
        onError: (_) {
          messenger?.hideCurrentSnackBar();
          launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        },
      );
    } catch (_) {
      messenger?.hideCurrentSnackBar();
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  static Future<void> _mostrar(BuildContext context, String nombre, String url) {
    return abrirHoja<void>(context, builder: (hoja) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AsaHoja(),
            const SizedBox(height: 6),
            Row(
              children: [
                aureLogo(size: 34),
                const SizedBox(width: 12),
                Expanded(child: Text(t('act.titulo'), style: serif(26))),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              t('act.texto', {'v': nombre}),
              style: sans(15, color: AureColors.gris),
            ),
            const SizedBox(height: 22),
            Pressable(
              label: t('act.descargar'),
              onTap: () {
                Navigator.pop(hoja);
                _instalar(context, url);
              },
              child: Container(
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AureColors.dorado,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  t('act.descargar'),
                  style: sans(16, weight: FontWeight.w600, color: AureColors.negro),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(hoja),
                child: Text(t('act.luego'), style: sans(14, color: AureColors.gris)),
              ),
            ),
          ],
        ),
      );
    });
  }
}
