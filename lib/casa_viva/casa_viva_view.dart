import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../i18n.dart';
import '../reposo.dart';
import '../screens/home.dart';
import '../screens/scenes.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'estancia_viva.dart';
import 'mandos.dart';
import 'modos.dart';
import 'plantas.dart';
import 'tele.dart';
import 'vivienda.dart';
import 'vivo.dart';

/// Qué habitación se está viendo (la comparten el móvil, la tablet y el reposo).
final estanciaVista = ValueNotifier<String?>(null);

/// Las habitaciones de la casa, grandes y con su luz real. Se pasa de una a otra deslizando.
class PasaEstancias extends StatefulWidget {
  const PasaEstancias({super.key, required this.home, required this.estancias, this.fundido = .74});

  final HaHome home;
  final List<Estancia> estancias;
  final double fundido;

  @override
  State<PasaEstancias> createState() => _PasaEstanciasState();
}

class _PasaEstanciasState extends State<PasaEstancias> {
  late final PageController _paginas;
  bool _solo = false;

  int get _indice => math.max(0, widget.estancias.indexWhere((e) => e.id == estanciaVista.value));

  @override
  void initState() {
    super.initState();
    _paginas = PageController(initialPage: _indice);
    estanciaVista.addListener(_ir);
  }

  @override
  void dispose() {
    estanciaVista.removeListener(_ir);
    _paginas.dispose();
    super.dispose();
  }

  void _ir() {
    if (_solo || !_paginas.hasClients) return;
    final i = _indice, ahora = _paginas.page ?? 0;
    if ((ahora - i).abs() < .01) return;
    if ((ahora - i).abs() > 1.5) {
      _paginas.jumpToPage(i);
    } else {
      _paginas.animateToPage(i, duration: const Duration(milliseconds: 520), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      controller: _paginas,
      itemCount: widget.estancias.length,
      onPageChanged: (i) {
        Tacto.toque();
        _solo = true;
        estanciaVista.value = widget.estancias[i].id;
        _solo = false;
      },
      itemBuilder: (context, i) => _Estancia(home: widget.home, estancia: widget.estancias[i], fundido: widget.fundido),
    );
  }
}

class _Estancia extends StatelessWidget {
  const _Estancia({required this.home, required this.estancia, required this.fundido});

  final HaHome home;
  final Estancia estancia;
  final double fundido;

  /// Los puntos no se meten debajo de la cabecera ni del nombre: se apartan un poco y, si no basta, no salen.
  static double? _alto(double y, double min, double max) {
    if (max <= min) return y;
    final v = y.clamp(min, max).toDouble();
    return (v - y).abs() > 64 ? null : v;
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      // La imagen no se da la vuelta en árabe: es la casa de verdad.
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(builder: (context, c) {
        final r = estancia.corte(c.maxWidth, c.maxHeight);
        final arriba = MediaQuery.paddingOf(context).top + 78;
        return Stack(
          fit: StackFit.expand,
          children: [
            EstanciaViva(home: home, estancia: estancia, fundido: fundido),
            if (estancia.pantalla != null)
              Positioned.fromRect(
                rect: Rect.fromLTWH(
                  (estancia.pantalla!.left - r.left) / r.width * c.maxWidth,
                  (estancia.pantalla!.top - r.top) / r.height * c.maxHeight,
                  estancia.pantalla!.width / r.width * c.maxWidth,
                  estancia.pantalla!.height / r.height * c.maxHeight,
                ),
                child: ListenableBuilder(
                  listenable: Listenable.merge([home, Vivo.i]),
                  builder: (_, __) => PantallaTele(
                    puesto: TeleViva.puesto(home, estancia.capas.where((c) => c.tipo == TipoCapa.tele).firstOrNull?.entidad),
                  ),
                ),
              ),
            for (final p in estancia.puntos)
              if (r.contains(Offset(p.x, p.y)))
                if (_alto((p.y - r.top) / r.height * c.maxHeight, arriba, c.maxHeight - 96) case final y?)
                  Positioned(
                    left: (p.x - r.left) / r.width * c.maxWidth - 30,
                    top: y - 30,
                    child: PuntoTocable(home: home, id: p.entidad),
                  ),
          ],
        );
      }),
    );
  }
}

/// Aro sobre el aparato: se toca en la propia imagen.
class PuntoTocable extends StatefulWidget {
  const PuntoTocable({super.key, required this.home, required this.id});

  final HaHome home;
  final String id;

  @override
  State<PuntoTocable> createState() => _PuntoTocableState();
}

class _PuntoTocableState extends State<PuntoTocable> with SingleTickerProviderStateMixin {
  late final AnimationController _late = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void initState() {
    super.initState();
    // Late tres veces para que se vea que se puede tocar, y se queda quieto.
    unawaited(_late.repeat(count: 3).orCancel.catchError((_) {}));
  }

  @override
  void dispose() {
    _late.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.home, Vivo.i, _late]),
      builder: (context, _) {
        final e = widget.home.entities[widget.id];
        if (e == null) return const SizedBox.shrink();
        final si = aparatoEncendido(e);
        final color = e.domain == 'light' ? Vivo.i.color(e) : (AireCaliente.es(widget.home, widget.id) ? naranjaAire : AureColors.doradoClaro);
        final p = _late.value;
        // Con la tele encendida, su pantalla ya dice qué hay puesto: el aro sobra.
        final enTele = e.domain == 'remote' ? TeleViva.puesto(widget.home, widget.id) : null;
        return Semantics(
          button: true,
          toggled: si,
          label: enTele == null ? e.name : '${e.name}, ${enTele.nombre}',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => tocarAparato(context, widget.home, widget.id),
            child: SizedBox.square(
              dimension: 60,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (_late.isAnimating && (enTele == null || !enTele.propia))
                    Container(
                      width: 20 + 34 * p,
                      height: 20 + 34 * p,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withValues(alpha: .8 * (1 - p)), width: 1.6),
                      ),
                    ),
                  if (enTele == null || !enTele.propia) AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: si ? color : const Color(0x33000000),
                      border: Border.all(color: Colors.white, width: 2.2),
                      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 6)],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Miniaturas vivas para ir de una habitación a otra.
class Miniaturas extends StatelessWidget {
  const Miniaturas({super.key, required this.home, required this.estancias, this.alto = 66});

  final HaHome home;
  final List<Estancia> estancias;
  final double alto;

  @override
  Widget build(BuildContext context) {
    Widget mini(Estancia e, bool actual) => Pressable(
          label: e.nombre,
          onTap: () => estanciaVista.value = e.id,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                height: alto,
                padding: EdgeInsets.all(actual ? 3 : 0),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: actual ? AureColors.crema : Colors.transparent, width: 2),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(actual ? 13 : 16),
                  child: EstanciaViva(home: home, estancia: e, mini: true),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                e.nombre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(13, weight: FontWeight.w600, color: actual ? AureColors.crema : AureColors.gris),
              ),
            ],
          ),
        );
    return ValueListenableBuilder<String?>(
      valueListenable: estanciaVista,
      builder: (context, vista, _) {
        final actual = estancias.any((e) => e.id == vista) ? vista : estancias.first.id;
        if (estancias.length <= 4) {
          return Row(
            children: [
              for (final (i, e) in estancias.indexed) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: mini(e, e.id == actual)),
              ],
            ],
          );
        }
        return SizedBox(
          height: alto + 30,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: estancias.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) => SizedBox(width: alto * 1.45, child: mini(estancias[i], estancias[i].id == actual)),
          ),
        );
      },
    );
  }
}

/// Nombre de la habitación y cómo está, centrados.
class TituloEstancia extends StatelessWidget {
  const TituloEstancia({super.key, required this.home, required this.estancia, this.tamano = 42});

  final HaHome home;
  final Estancia estancia;
  final double tamano;

  @override
  Widget build(BuildContext context) {
    const sombra = [Shadow(color: Color(0xCC000000), blurRadius: 16)];
    return ListenableBuilder(
      listenable: Listenable.merge([home, Vivo.i, AireCaliente.cambios]),
      builder: (context, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: Column(
          key: ValueKey(estancia.id),
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(estancia.nombre, textAlign: TextAlign.center, style: serif(tamano, height: 1.1).copyWith(shadows: sombra)),
            const SizedBox(height: 4),
            Text(
              estadoEstancia(home, estancia),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(15, color: const Color(0xFFE6DCCB)).copyWith(shadows: sombra),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barra de arriba, igual a los dos lados: reposo, Auré y tu perfil.
class CabeceraViva extends StatelessWidget {
  const CabeceraViva({super.key, required this.home, required this.alPerfil, this.iconoPerfil = Icons.person_outline});

  final HaHome home;
  final VoidCallback alPerfil;
  final IconData iconoPerfil;

  @override
  Widget build(BuildContext context) {
    Widget boton(IconData i, String nombre, VoidCallback alTocar) => Pressable(
          label: nombre,
          onTap: alTocar,
          child: Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x8A0E0E10)),
            child: Icon(i, size: 21, color: AureColors.crema),
          ),
        );
    return Row(
      children: [
        boton(Icons.nights_stay_outlined, t('ajustes.reposo'), Reposo.i.mostrar),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  aureLogo(size: 24),
                  const SizedBox(width: 10),
                  Text('AURÉ', style: marca(19, spacing: 6)),
                ],
              ),
              if (home is CasaDeMuestra && Muestra.volver != null)
                Pressable(
                  label: t('villa.volver'),
                  onTap: () => Muestra.volver?.call(),
                  child: Container(
                    margin: const EdgeInsets.only(top: 5),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0xB30E0E10), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x55D4B57A))),
                    child: Text(t('villa.volver'), style: sans(13, weight: FontWeight.w600, color: AureColors.doradoClaro)),
                  ),
                )
              else if (home is CasaDeMuestra)
                Text(t('viva.muestra'), style: sans(12, color: AureColors.doradoClaro))
              else
                ListenableBuilder(
                  listenable: home,
                  builder: (_, __) => Text(
                    saludoPersonal(home),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(12, color: const Color(0xFFE6DCCB)),
                  ),
                ),
            ],
          ),
        ),
        boton(iconoPerfil, t('nav.ajustes'), alPerfil),
      ],
    );
  }
}

/// Escenas en parejas, todas del mismo tamaño.
class EscenasEnPareja extends StatelessWidget {
  const EscenasEnPareja({super.key, required this.home, this.columnas = 2});

  final HaHome home;
  final int columnas;

  @override
  Widget build(BuildContext context) {
    final lista = escenasDe(home);
    return LayoutBuilder(builder: (context, c) {
      final ancho = (c.maxWidth - 12 * (columnas - 1)) / columnas;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.center,
        children: [
          for (final e in lista) SizedBox(width: ancho, height: 140, child: SceneCard(escena: e, home: home, compacta: true)),
        ],
      );
    });
  }
}

/// Panel de la tablet: la habitación llena la mitad izquierda, con todo centrado encima.
class PanelCasaViva extends StatelessWidget {
  const PanelCasaViva({super.key, required this.home, required this.vivienda, required this.alAjustes});

  final HaHome home;
  final Vivienda vivienda;
  final VoidCallback alAjustes;

  @override
  Widget build(BuildContext context) {
    final estancias = vivienda.visibles(home);
    return ValueListenableBuilder<String?>(
      valueListenable: estanciaVista,
      builder: (context, vista, _) {
        final e = estancias.firstWhere((x) => x.id == vista, orElse: () => estancias.first);
        return LayoutBuilder(builder: (context, c) {
          final bajo = c.maxHeight < 700;
          return Stack(
            fit: StackFit.expand,
            children: [
              PasaEstancias(home: home, estancias: estancias, fundido: 1),
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xB30A0A0C), Color(0x000A0A0C), Color(0x000A0A0C), Color(0xE60A0A0C)],
                      stops: [0, .2, .52, 1],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(26, bajo ? 14 : 22, 26, bajo ? 14 : 22),
                child: Column(
                  children: [
                    CabeceraViva(home: home, alPerfil: alAjustes, iconoPerfil: Icons.tune),
                    SizedBox(height: bajo ? 2 : 10),
                    IgnorePointer(child: Reloj(style: serif(bajo ? 46 : 64, height: 1.05).copyWith(shadows: const [Shadow(color: Color(0x99000000), blurRadius: 22)]))),
                    const Spacer(),
                    IgnorePointer(child: TituloEstancia(home: home, estancia: e, tamano: bajo ? 34 : 42)),
                    SizedBox(height: bajo ? 10 : 16),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: vivienda.grande ? 420 : 460),
                      child: vivienda.grande
                          ? BotonCasa(home: home, vivienda: vivienda, estancia: e, sobreImagen: true)
                          : Miniaturas(home: home, estancias: estancias, alto: bajo ? 52 : 66),
                    ),
                  ],
                ),
              ),
            ],
          );
        });
      },
    );
  }
}
