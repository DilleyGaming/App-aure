import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../home_admin.dart';
import '../i18n.dart';
import '../theme.dart';
import 'color_luz.dart';

Future<bool> confirmarAccionAdministrativa(
    BuildContext context, HaHome home, HomeAdminAction action) async {
  try {
    final prepared = await home.homeAdmin.prepare(action);
    if (!context.mounted) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AureColors.panelAlto,
        title: Text(t('admin.confirmar'), style: serif(24)),
        content: Text(prepared.message, style: sans(15)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(t('comun.cancelar'),
                style: sans(14, color: AureColors.gris)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(t('admin.aplicar'),
                style: sans(14, color: AureColors.dorado)),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;
    final result = await home.homeAdmin.confirm(prepared.confirmationToken);
    if (!result.changed) return false;
    await home.refrescarAdministracion();
    if (!context.mounted) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message ?? t('admin.aplicado')),
        action: SnackBarAction(
          label: t('admin.deshacer'),
          onPressed: () => prepararDeshacer(context, home),
        ),
      ),
    );
    return true;
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_mensajeError(error))));
    }
    return false;
  }
}

Future<void> prepararDeshacer(BuildContext context, HaHome home) async {
  try {
    final prepared = await home.homeAdmin.prepareUndo();
    if (!context.mounted) return;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AureColors.panelAlto,
        title: Text(t('admin.deshacer'), style: serif(24)),
        content: Text(prepared.message, style: sans(15)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(t('comun.cancelar'))),
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(t('admin.confirmarDeshacer'))),
        ],
      ),
    );
    if (accepted != true) return;
    await home.homeAdmin.confirm(prepared.confirmationToken);
    await home.refrescarAdministracion();
    if (context.mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('admin.deshacido'))));
  } catch (error) {
    if (context.mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_mensajeError(error))));
  }
}

String _mensajeError(Object error) =>
    error is HomeAdminException ? error.message : t('admin.error');

Future<String?> pedirTexto(BuildContext context, String title,
    {String initial = '', String? label, bool allowEmpty = false}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AureColors.panelAlto,
      title: Text(title, style: serif(24)),
      content: TextField(
        controller: controller,
        autofocus: true,
        style: sans(15),
        decoration: InputDecoration(labelText: label ?? title),
        onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(t('comun.cancelar'))),
        TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(t('comun.guardar'))),
      ],
    ),
  );
  controller.dispose();
  if (result == null || (!allowEmpty && result.trim().isEmpty)) return null;
  return result.trim();
}

Future<void> abrirAdministracionAparato(
    BuildContext context, HaHome home, HaEntity entity) async {
  if (!home.esPropietario) return;
  final aliases = home.aliasesOf(entity.id);
  final option = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: AureColors.panelAlto,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(entity.name, style: serif(22)),
            subtitle: Text(entity.id, style: sans(12, color: AureColors.gris)),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: Text(t('admin.cambiarNombre')),
            onTap: () => Navigator.pop(sheetContext, 'rename'),
          ),
          ListTile(
            leading: const Icon(Icons.drive_file_move_outline),
            title: Text(t('admin.mover')),
            onTap: () => Navigator.pop(sheetContext, 'move'),
          ),
          if (entity.domain == 'light')
            ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: Text(t('admin.color')),
              onTap: () => Navigator.pop(sheetContext, 'color'),
            ),
          ListTile(
            leading: const Icon(Icons.record_voice_over_outlined),
            title: Text(t('admin.aliases')),
            subtitle: Text(
                aliases.isEmpty ? t('admin.sinAliases') : aliases.join(' · ')),
            onTap: () => Navigator.pop(sheetContext, 'aliases'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || option == null) return;
  switch (option) {
    case 'rename':
      final name = await pedirTexto(context, t('admin.cambiarNombre'),
          initial: entity.name);
      if (name != null && context.mounted) {
        await confirmarAccionAdministrativa(
            context, home, HomeAdminAction.renameDevice(entity.id, name));
      }
      return;
    case 'move':
      final area = await showDialog<HaArea>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          backgroundColor: AureColors.panelAlto,
          title: Text(t('admin.mover'), style: serif(22)),
          children: [
            for (final area in home.areas)
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialogContext, area),
                  child: Text(area.name)),
          ],
        ),
      );
      if (area != null && context.mounted) {
        await confirmarAccionAdministrativa(
            context, home, HomeAdminAction.moveDevice(entity.id, area.name));
      }
      return;
    case 'color':
      await abrirColorLuz(context, home, entity.id);
      return;
    case 'aliases':
      final value = await pedirTexto(
        context,
        t('admin.aliases'),
        initial: aliases.join(', '),
        label: t('admin.aliasesAyuda'),
        allowEmpty: true,
      );
      if (value != null && context.mounted) {
        final updated = value
            .split(',')
            .map((a) => a.trim())
            .where((a) => a.isNotEmpty)
            .toSet()
            .toList();
        await confirmarAccionAdministrativa(
            context, home, HomeAdminAction.setAliases(entity.id, updated));
      }
      return;
  }
}
