import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/hoja.dart';

/// Atajos de voz: "cuando diga X, haz Y". Se guardan en Home Assistant y responden al instante
/// (sin pasar por la IA), tanto desde la app como desde los micrófonos.
class SeccionAtajos extends StatelessWidget {
  const SeccionAtajos({super.key, required this.home});

  final HaHome home;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: home,
      builder: (context, _) {
        final atajos = home.atajos;
        return Container(
          padding: const EdgeInsets.fromLTRB(18, 16, 8, 12),
          decoration: aureCard(radius: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.record_voice_over_outlined, color: AureColors.dorado),
                  const SizedBox(width: 14),
                  Expanded(child: Text(t('atajo.titulo'), style: sans(16, weight: FontWeight.w500))),
                  IconButton(
                    tooltip: t('atajo.nuevo'),
                    onPressed: () => abrirEditorAtajo(context, home),
                    icon: const Icon(Icons.add_circle_outline, color: AureColors.dorado),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 38, end: 10),
                child: Text(t('atajo.pista'), style: sans(13, color: AureColors.gris)),
              ),
              if (atajos.isNotEmpty) const SizedBox(height: 8),
              for (final a in atajos)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 38),
                  child: Row(
                    children: [
                      Expanded(child: Text('«${a.$2}»', style: sans(14))),
                      IconButton(
                        tooltip: t('atajo.borrar'),
                        onPressed: () async {
                          Tacto.toque();
                          await home.borrarAutomatizacion(a.$1);
                        },
                        icon: const Icon(Icons.close, size: 18, color: AureColors.gris),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> abrirEditorAtajo(BuildContext context, HaHome home) {
  return abrirHoja<void>(context, builder: (_) => _EditorAtajo(home: home));
}

class _EditorAtajo extends StatefulWidget {
  const _EditorAtajo({required this.home});

  final HaHome home;

  @override
  State<_EditorAtajo> createState() => _EditorAtajoState();
}

class _EditorAtajoState extends State<_EditorAtajo> {
  final _frases = TextEditingController();
  final _ordenes = TextEditingController();
  final _respuesta = TextEditingController();
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _frases.dispose();
    _ordenes.dispose();
    _respuesta.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final frases = _frases.text.split(RegExp(r'[,\n]')).map((f) => f.trim()).where((f) => f.isNotEmpty).toList();
    final ordenes = _ordenes.text.split(RegExp(r'[;\n]')).map((f) => f.trim()).where((f) => f.isNotEmpty).toList();
    if (frases.isEmpty || ordenes.isEmpty) {
      setState(() => _error = t('atajo.falta'));
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    final error = await widget.home.crearAtajo(frases: frases, ordenes: ordenes, respuesta: _respuesta.text.trim());
    if (!mounted) return;
    if (error == null) {
      Tacto.confirmar();
      Navigator.of(context).pop();
    } else {
      setState(() {
        _guardando = false;
        _error = error;
      });
    }
  }

  InputDecoration _deco(String pista) => InputDecoration(
        hintText: pista,
        hintStyle: sans(14, color: AureColors.grisOscuro),
        filled: true,
        fillColor: AureColors.panel,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AureColors.linea),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AureColors.dorado),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AureColors.negro,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 22, 22, 22 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t('atajo.nuevo'), style: serif(24)),
            const SizedBox(height: 18),
            Text(t('atajo.frase'), style: sans(13, color: AureColors.dorado)),
            const SizedBox(height: 6),
            TextField(controller: _frases, style: sans(15), decoration: _deco(t('atajo.fraseHint'))),
            const SizedBox(height: 16),
            Text(t('atajo.ordenes'), style: sans(13, color: AureColors.dorado)),
            const SizedBox(height: 6),
            TextField(
              controller: _ordenes,
              style: sans(15),
              minLines: 3,
              maxLines: 6,
              decoration: _deco(t('atajo.ordenesHint')),
            ),
            const SizedBox(height: 16),
            Text(t('atajo.respuesta'), style: sans(13, color: AureColors.dorado)),
            const SizedBox(height: 6),
            TextField(controller: _respuesta, style: sans(15), decoration: _deco(t('atajo.respuestaHint'))),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: sans(13, color: Colors.redAccent)),
            ],
            const SizedBox(height: 20),
            Pressable(
              label: t('atajo.guardar'),
              onTap: _guardando ? null : _guardar,
              child: Container(
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AureColors.dorado, borderRadius: BorderRadius.circular(26)),
                child: _guardando
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AureColors.negro))
                    : Text(t('atajo.guardar'), style: sans(16, weight: FontWeight.w600, color: AureColors.negro)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
