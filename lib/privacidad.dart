import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'fondo_avisos.dart';
import 'ha/ha_home.dart';
import 'i18n.dart';
import 'perfil.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/hoja.dart';

/// Privacidad (RGPD y PDPL de los Emiratos): conformidad la primera vez, política completa,
/// qué se guarda y botones para borrar los datos.
class Privacidad {
  Privacidad._();

  static const _almacen = FlutterSecureStorage();

  /// Versión de la política. Si cambia, se vuelve a pedir conformidad.
  static const version = '1';

  static Future<bool> aceptada() async => (await _almacen.read(key: 'privacidad_aceptada')) == version;

  static Future<void> pedirSiFalta(BuildContext context) async {
    if (await aceptada() || !context.mounted) return;
    await abrirHoja<void>(context, builder: (_) => const _Conformidad());
  }

  static Future<void> aceptar() async {
    await _almacen.write(key: 'privacidad_aceptada', value: version);
    await _almacen.write(key: 'privacidad_fecha', value: DateTime.now().toIso8601String());
  }

  /// Texto de la política en el idioma de la app (español o inglés; el resto, en inglés).
  static Future<String> texto() async {
    final archivo = I18n.i.idioma == Idioma.es ? 'privacidad_es' : 'privacidad_en';
    try {
      return await rootBundle.loadString('assets/legal/$archivo.md');
    } catch (_) {
      return '';
    }
  }
}

class _Conformidad extends StatelessWidget {
  const _Conformidad();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.shield_outlined, color: AureColors.dorado, size: 30),
            const SizedBox(height: 14),
            Text(t('priv.titulo'), style: serif(26)),
            const SizedBox(height: 12),
            Text(t('priv.resumen'), style: sans(15, color: AureColors.gris).copyWith(height: 1.45)),
            const SizedBox(height: 18),
            Pressable(
              label: t('priv.leer'),
              onTap: () => abrirPolitica(context),
              child: Text(t('priv.leer'), style: sans(15, color: AureColors.dorado, weight: FontWeight.w600)),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () async {
                  await Privacidad.aceptar();
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: Text(t('priv.acepto')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Política de privacidad completa.
Future<void> abrirPolitica(BuildContext context) async {
  final texto = await Privacidad.texto();
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      backgroundColor: AureColors.negro,
      appBar: AppBar(backgroundColor: AureColors.negro, title: Text(t('priv.politica'), style: sans(17))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
          children: [
            for (final linea in texto.split('\n'))
              if (linea.startsWith('# '))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(linea.substring(2), style: serif(26)),
                )
              else if (linea.startsWith('## '))
                Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 6),
                  child: Text(linea.substring(3), style: sans(16, weight: FontWeight.w600, color: AureColors.dorado)),
                )
              else if (linea.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    linea.replaceAll('**', '').replaceFirst(RegExp(r'^- '), '•  '),
                    style: sans(14, color: AureColors.crema).copyWith(height: 1.45),
                  ),
                ),
          ],
        ),
      ),
    ),
  ));
}

/// Bloque de Ajustes: idioma automático, avisos con la app cerrada y privacidad.
class AjustesExtra extends StatefulWidget {
  const AjustesExtra({super.key, required this.home});

  final HaHome home;

  @override
  State<AjustesExtra> createState() => _AjustesExtraState();
}

class _AjustesExtraState extends State<AjustesExtra> {
  bool _fondo = true;

  @override
  void initState() {
    super.initState();
    FondoAvisos.activado().then((v) {
      if (mounted) setState(() => _fondo = v);
    });
  }

  Widget _fila(IconData icono, String titulo, String sub, {Widget? final_, VoidCallback? alTocar}) {
    final contenido = Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      decoration: aureCard(radius: 18),
      child: Row(
        children: [
          Icon(icono, color: AureColors.dorado),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: sans(16, weight: FontWeight.w500)),
                Text(sub, style: sans(13, color: AureColors.gris)),
              ],
            ),
          ),
          if (final_ != null) final_ else const Icon(Icons.chevron_right, color: AureColors.gris),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: alTocar == null ? contenido : Pressable(label: titulo, onTap: alTocar, child: contenido),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: I18n.i,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _fila(Icons.translate, t('idioma.auto'), t('idioma.autoSub'),
              final_: AureToggle(value: I18n.i.automatico, onChanged: I18n.i.cambiarAutomatico)),
          _fila(Icons.notifications_active_outlined, t('fondo.titulo'), t('fondo.sub'),
              final_: AureToggle(
                value: _fondo,
                onChanged: (v) async {
                  setState(() => _fondo = v);
                  await FondoAvisos.cambiar(v);
                },
              )),
          _fila(Icons.shield_outlined, t('priv.titulo'), t('priv.sub'),
              alTocar: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => PrivacidadVista(home: widget.home),
                  ))),
        ],
      ),
    );
  }
}

/// Ajustes → Privacidad.
class PrivacidadVista extends StatelessWidget {
  const PrivacidadVista({super.key, required this.home});

  final HaHome home;

  Future<bool> _confirmar(BuildContext context, String titulo, String texto) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: AureColors.panel,
        title: Text(titulo, style: sans(18, weight: FontWeight.w600)),
        content: Text(texto, style: sans(14, color: AureColors.gris).copyWith(height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: Text(t('comun.cancelar'))),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: Text(t('priv.borrar'))),
        ],
      ),
    );
    return r == true;
  }

  void _hecho(BuildContext context, String texto) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(texto)));
  }

  @override
  Widget build(BuildContext context) {
    final quien = PerfilStore.i.nombre(home);
    Widget boton(IconData icono, String titulo, String sub, Future<void> Function() accion) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Pressable(
            label: titulo,
            onTap: accion,
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
              decoration: aureCard(radius: 18),
              child: Row(
                children: [
                  Icon(icono, color: AureColors.dorado),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(titulo, style: sans(16, weight: FontWeight.w500)),
                        Text(sub, style: sans(13, color: AureColors.gris)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    return Scaffold(
      backgroundColor: AureColors.negro,
      appBar: AppBar(backgroundColor: AureColors.negro, title: Text(t('priv.titulo'), style: sans(17))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 40),
          children: [
            Text(t('priv.resumen'), style: sans(15, color: AureColors.gris).copyWith(height: 1.45)),
            const SizedBox(height: 20),
            boton(Icons.description_outlined, t('priv.politica'), t('priv.politicaSub'), () => abrirPolitica(context)),
            boton(Icons.smart_toy_outlined, t('priv.borrarIa'), t('priv.borrarIaSub'), () async {
              if (!await _confirmar(context, t('priv.borrarIa'), t('priv.borrarIaSub'))) return;
              home.lanzarEvento('aure_borrar_datos', {'persona': quien, 'que': 'conversaciones'});
              if (context.mounted) _hecho(context, t('priv.pedido'));
            }),
            if (home.esAdmin)
              boton(Icons.history_toggle_off, t('priv.borrarCasa'), t('priv.borrarCasaSub'), () async {
                if (!await _confirmar(context, t('priv.borrarCasa'), t('priv.borrarCasaSub'))) return;
                await home.service('recorder', 'purge', {'keep_days': 0, 'repack': true});
                home.lanzarEvento('aure_borrar_datos', {'persona': quien, 'que': 'casa'});
                if (context.mounted) _hecho(context, t('priv.hecho'));
              }),
            boton(Icons.phone_android_outlined, t('priv.borrarMovil'), t('priv.borrarMovilSub'), () async {
              if (!await _confirmar(context, t('priv.borrarMovil'), t('priv.borrarMovilSub'))) return;
              // Se borran preferencias, historial e idioma de este móvil; la conexión con la casa se mantiene.
              const almacen = FlutterSecureStorage();
              final todo = await almacen.readAll();
              const mantener = {'url', 'url_fuera', 'token', 'refresh_token', 'casas_guardadas', 'casa_activa', 'privacidad_aceptada', 'privacidad_fecha'};
              for (final clave in todo.keys) {
                if (!mantener.contains(clave)) await almacen.delete(key: clave);
              }
              if (context.mounted) _hecho(context, t('priv.hecho'));
            }),
            const SizedBox(height: 14),
            Text(t('priv.contacto'), style: sans(13, color: AureColors.gris).copyWith(height: 1.4)),
          ],
        ),
      ),
    );
  }
}
