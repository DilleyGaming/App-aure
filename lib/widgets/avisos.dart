import 'dart:async';

import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../theme.dart';
import 'common.dart';

/// Aviso de una orden fallida. Se monta en MaterialApp.builder para quedar
/// por encima de todas las rutas, hojas y modos de pantalla.
class AvisoOrdenOverlay extends StatelessWidget {
  const AvisoOrdenOverlay({super.key, required this.home});

  final HaHome home;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AvisoOrden?>(
      valueListenable: home.avisoOrden,
      builder: (context, aviso, _) {
        if (aviso == null) return const SizedBox.shrink();
        return PositionedDirectional(
          top: 0,
          start: 16,
          end: 16,
          child: SafeArea(
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.topCenter,
                child: Material(
                  color: AureColors.panelAlto,
                  elevation: 8,
                  shadowColor: Colors.black45,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 620),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    decoration: BoxDecoration(
                      border: Border.all(color: AureColors.dorado.withValues(alpha: 0.45)),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, color: AureColors.dorado),
                        const SizedBox(width: 12),
                        Flexible(child: Text(aviso.texto, style: sans(14))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Píldora dorada que baja desde arriba: "Modo cena activado".
class Avisos {
  Avisos._();

  static OverlayEntry? _actual;
  static Timer? _timer;

  static void mostrar(BuildContext context, String texto, {IconData icono = Icons.check, (String, VoidCallback)? accion}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _timer?.cancel();
    _actual?.remove();
    final clave = GlobalKey<_PildoraState>();
    final entrada = OverlayEntry(builder: (_) => _Pildora(
          key: clave,
          texto: texto,
          icono: icono,
          accion: accion == null
              ? null
              : (
                  accion.$1,
                  () {
                    accion.$2();
                    unawaited(clave.currentState?.salir());
                  }
                ),
        ));
    _actual = entrada;
    overlay.insert(entrada);
    _timer = Timer(Duration(milliseconds: accion == null ? 2600 : 8000), () async {
      await clave.currentState?.salir();
      if (_actual == entrada) {
        entrada.remove();
        _actual = null;
      }
    });
  }
}

class _Pildora extends StatefulWidget {
  const _Pildora({super.key, required this.texto, required this.icono, this.accion});

  final String texto;
  final IconData icono;
  final (String, VoidCallback)? accion;

  @override
  State<_Pildora> createState() => _PildoraState();
}

class _PildoraState extends State<_Pildora> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  )..forward();

  Future<void> salir() async {
    if (mounted) await _c.reverse();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curva = CurvedAnimation(parent: _c, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 14,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: widget.accion == null,
        child: Center(
          child: FadeTransition(
            opacity: _c,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, -1.2), end: Offset.zero).animate(curva),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  padding: const EdgeInsets.fromLTRB(8, 8, 20, 8),
                  decoration: BoxDecoration(
                    color: AureColors.panelAlto,
                    borderRadius: BorderRadius.circular(40),
                    border: Border.all(color: AureColors.dorado.withValues(alpha: 0.6)),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 24, offset: const Offset(0, 8))],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: AureColors.dorado),
                        child: Icon(widget.icono, size: 18, color: AureColors.negro),
                      ),
                      const SizedBox(width: 12),
                      Flexible(child: Text(widget.texto, maxLines: 2, overflow: TextOverflow.ellipsis, style: sans(14.5, weight: FontWeight.w500))),
                      if (widget.accion != null)
                        Pressable(
                          label: widget.accion!.$1,
                          onTap: widget.accion!.$2,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(18, 10, 4, 10),
                            child: Text(widget.accion!.$1, style: sans(14.5, weight: FontWeight.w700, color: AureColors.dorado)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
