import 'package:flutter/material.dart';

import '../casa_viva/casa_viva_view.dart';
import '../casa_viva/estancia_viva.dart';
import '../casa_viva/plantas.dart';
import '../casa_viva/vivienda.dart';
import '../ha/ha_home.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/device_tile.dart';
import '../widgets/fondo.dart';
import '../widgets/room_art.dart';
import '../widgets/shimmer.dart';

/// Una habitación para mostrar: un área real o "Otros dispositivos".
class Habitacion {
  const Habitacion(this.areaId, this.nombre, this.aparatos);

  final String? areaId;
  final String nombre;
  final List<HaEntity> aparatos;

  int get encendidos => aparatos.where((e) => e.isOn || e.state == 'open' || e.state == 'playing').length;

  String get resumen {
    final n = aparatos.length;
    if (n == 1) return encendidos == 0 ? t('hab.unAparato') : t('hab.unoActivo');
    return encendidos == 0 ? t('hab.aparatos', {'n': '$n'}) : t('hab.activos', {'a': '$encendidos', 'n': '$n'});
  }

  String get etiqueta => 'habitacion-${areaId ?? 'otros'}';
}

List<Habitacion> habitacionesDe(HaHome home) {
  final lista = <Habitacion>[
    for (final a in home.areas) Habitacion(a.id, a.name, home.inArea(a.id)),
  ].where((h) => h.aparatos.isNotEmpty).toList();
  final otros = home.inArea(null);
  if (otros.isNotEmpty) lista.add(Habitacion(null, t('hab.otros'), otros));
  return lista;
}

/// Abre la ficha de una habitación: la tarjeta "se abre" y se convierte en la página.
void abrirHabitacion(BuildContext context, HaHome home, Habitacion h) {
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 520),
      reverseTransitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (_, __, ___) => RoomPage(home: home, habitacion: h),
      transitionsBuilder: (_, anim, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: const Interval(0.2, 1, curve: Curves.easeOut)),
        child: child,
      ),
    ),
  );
}

/// Ficha completa de una habitación.
class RoomPage extends StatelessWidget {
  const RoomPage({super.key, required this.home, required this.habitacion});

  final HaHome home;
  final Habitacion habitacion;

  @override
  Widget build(BuildContext context) {
    final h = habitacion;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: FondoVivo(
        home: home,
        child: SafeArea(
          child: ListenableBuilder(
            listenable: home,
            builder: (context, _) {
              final aparatos = home.inArea(h.areaId);
              final luces = aparatos.where((e) => e.domain == 'light' && e.isOn).map((e) => e.id).toList();
              final encendida = luces.isNotEmpty;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: IconButton(
                          tooltip: t('comun.cerrar'),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.arrow_back, color: AureColors.gris),
                        ),
                      ),
                      Hero(
                        tag: h.etiqueta,
                        child: Material(
                          color: Colors.transparent,
                          child: Viviendas.i.para(home)?.deArea(home, h.areaId) != null
                              ? _FichaViva(home: home, estancia: Viviendas.i.para(home)!.deArea(home, h.areaId)!, nombre: h.nombre)
                              : Container(
                            padding: const EdgeInsets.all(22),
                            decoration: aureCard(active: encendida, radius: 28),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(h.nombre, style: serif(34)),
                                      const SizedBox(height: 6),
                                      Text(
                                        t('hab.activos', {'a': '${aparatos.where((e) => e.isOn || e.state == 'open' || e.state == 'playing').length}', 'n': '${aparatos.length}'}),
                                        style: sans(14, color: AureColors.gris),
                                      ),
                                    ],
                                  ),
                                ),
                                IlustracionEstancia(tipoEstancia(h.nombre), encendida: encendida, alto: 72),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (luces.isNotEmpty)
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: () {
                              Tacto.encender();
                              home.service('light', 'turn_off', {'entity_id': luces});
                            },
                            child: Text(t('hab.apagarLuces'), style: sans(14, color: AureColors.dorado)),
                          ),
                        )
                      else
                        const SizedBox(height: 18),
                      for (final e in aparatos)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: DeviceTile(key: ValueKey(e.id), entity: e, home: home),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Cuadrícula de habitaciones.
class RoomsGrid extends StatelessWidget {
  const RoomsGrid({super.key, required this.home, this.limite});

  final HaHome home;
  final int? limite;

  @override
  Widget build(BuildContext context) {
    var lista = habitacionesDe(home);
    if (limite != null && lista.length > limite!) lista = lista.take(limite!).toList();
    if (lista.isEmpty) {
      if (home.status == HaStatus.connecting) {
        return const Siluetas(cantidad: 2, alto: 150);
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(t('hab.vacia'), style: sans(14, color: AureColors.gris)),
      );
    }
    return LayoutBuilder(
      builder: (context, c) {
        final columnas = c.maxWidth >= 640 ? 3 : 2;
        final ancho = (c.maxWidth - 12 * (columnas - 1)) / columnas;
        final suelta = columnas == 2 && lista.length.isOdd;
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (i, h) in lista.indexed)
              SizedBox(
                width: suelta && i == lista.length - 1 ? c.maxWidth : ancho,
                height: ancho / 1.05,
                child: Pressable(
                label: h.nombre,
                onTap: () => abrirHabitacion(context, home, h),
                child: Hero(
                  tag: h.etiqueta,
                  child: Material(
                    color: Colors.transparent,
                    child: Viviendas.i.para(home)?.deArea(home, h.areaId) != null
                        ? _FichaViva(
                            home: home,
                            estancia: Viviendas.i.para(home)!.deArea(home, h.areaId)!,
                            nombre: h.nombre,
                            detalle: h.resumen,
                          )
                        : AnimatedContainer(
                      duration: const Duration(milliseconds: 400),
                      padding: const EdgeInsets.all(16),
                      decoration: aureCard(active: h.encendidos > 0, radius: 24),
                      child: Column(
                        children: [
                          Expanded(
                            child: Center(
                              child: IlustracionEstancia(tipoEstancia(h.nombre), encendida: h.encendidos > 0, alto: 56),
                            ),
                          ),
                          Text(h.nombre, style: serif(19), maxLines: 1, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 2),
                          Text(
                            h.resumen,
                            style: sans(13, color: AureColors.gris),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              ),
          ],
        );
      },
    );
  }
}

/// Pestaña "Habitaciones".
class RoomsTab extends StatelessWidget {
  const RoomsTab({super.key, required this.home, this.alElegir});

  final HaHome home;

  /// En una casa grande, elegir una estancia lleva a verla en el inicio.
  final VoidCallback? alElegir;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: home,
      builder: (context, _) {
        final v = Viviendas.i.para(home);
        if (v != null && v.grande) {
          return PlanoCasa(
            home: home,
            vivienda: v,
            margen: const EdgeInsets.fromLTRB(20, 34, 20, 40),
            alElegir: (e) {
              estanciaVista.value = e.id;
              alElegir?.call();
            },
          );
        }
        final sinAreas = home.devices.isNotEmpty && home.devices.every((e) => home.areaOf(e.id) == null);
        return ListView(
          padding: const EdgeInsets.fromLTRB(22, 34, 22, 40),
          children: [
            Encabezado(t('nav.habitaciones'), subtitulo: t('hab.subtitulo')),
            const SizedBox(height: 20),
            RoomsGrid(home: home),
            if (sinAreas) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: aureCard(radius: 16),
                child: Text(t('hab.consejo'), style: sans(14, color: AureColors.gris)),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Habitación con su imagen real y la luz que tiene ahora: en la cuadrícula o en grande en su ficha.
class _FichaViva extends StatelessWidget {
  const _FichaViva({required this.home, required this.estancia, required this.nombre, this.detalle});

  final HaHome home;
  final Estancia estancia;
  final String nombre;
  final String? detalle;

  @override
  Widget build(BuildContext context) {
    final grande = detalle == null;
    final ficha = ClipRRect(
      borderRadius: BorderRadius.circular(grande ? 28 : 24),
      child: Stack(
        fit: StackFit.expand,
        children: [
          EstanciaViva(home: home, estancia: estancia, mini: !grande),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.center,
                end: Alignment.bottomCenter,
                colors: [Color(0x000A0A0C), Color(0xE00A0A0C)],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(nombre, textAlign: TextAlign.center, style: serif(grande ? 34 : 20), maxLines: 1, overflow: TextOverflow.ellipsis),
                if (detalle != null) Text(detalle!, textAlign: TextAlign.center, style: sans(13, color: const Color(0xFFE0D5C4))),
              ],
            ),
          ),
        ],
      ),
    );
    return grande ? AspectRatio(aspectRatio: 1.35, child: ficha) : ficha;
  }
}
