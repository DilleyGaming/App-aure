import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../acento.dart';
import '../ha/ha_home.dart';
import '../i18n.dart';
import '../screens/mando_tele.dart';
import '../theme.dart';
import '../widgets/color_luz.dart';
import '../widgets/common.dart';
import '../widgets/device_tile.dart';
import '../widgets/hoja.dart';
import 'luces_casa.dart';
import 'mandos.dart';
import 'mandos_villa.dart';
import 'tele.dart';
import 'vivienda.dart';
import 'vivo.dart';

/// Una cosa que se puede tocar en la estancia: sus luces, el agua, la puerta…
class Funcion {
  const Funcion(this.id, this.nombre, this.icono, this.activa, this.mandos);

  final String id;
  final String nombre;
  final IconData icono;
  final bool activa;
  final List<Widget> Function(BuildContext context) mandos;
}

final _agua = RegExp(r'piscina|pool|jacuzzi|hidro|agua|water|spa(_|\b)|depur|casc|burbuj|jet|bomba|pump');

/// Lo que hay en la estancia, agrupado por lo que uno quiere hacer. Nunca más de cinco cosas.
List<Funcion> funcionesDe(HaHome home, Vivienda vivienda, Estancia estancia) {
  final area = vivienda.areaDe(home, estancia);
  final suyos = {for (final c in estancia.mandos) c.entidad};
  final aqui = [
    if (area != null)
      for (final e in home.entities.values)
        if (home.areaOf(e.id) == area && !suyos.contains(e.id) && e.state != 'unavailable') e,
  ];
  List<HaEntity> de(String dominio) => [for (final e in aqui) if (e.domain == dominio) e];
  List<HaEntity> capas(TipoCapa tipo) => [for (final c in estancia.capas) if (c.tipo == tipo && home.entities[c.entidad] != null) home.entities[c.entidad]!];

  final luces = lucesDe(home, estancia);
  final aperturas = <String, HaEntity>{
    for (final x in estancia.tapas) if (home.entities[x.entidad] != null) x.entidad: home.entities[x.entidad]!,
    for (final e in de('cover')) e.id: e,
  }.values.toList();
  final cortinas = [for (final e in aperturas) if (!esAcceso(e)) e];
  final accesos = [for (final e in aperturas) if (esAcceso(e)) e];
  final seguridad = [...de('lock'), ...de('alarm_control_panel')], camaras = de('camera');
  final climas = de('climate'), fuegos = capas(TipoCapa.fuego), aires = capas(TipoCapa.aire);
  final teles = capas(TipoCapa.tele);
  final musica = [for (final m in de('media_player')) if (!teles.any((x) => m.id.split('.').last.startsWith(x.id.split('.').last))) m];
  bool deAgua(HaEntity e) => _agua.hasMatch('${e.id.split('.').last} ${e.name}'.toLowerCase());
  final interruptores = [...capas(TipoCapa.aparato), ...de('switch'), ...de('fan')];
  final climaAgua = [for (final c in climas) if (deAgua(c)) c], aire = [for (final c in climas) if (!deAgua(c)) c];
  final hayAgua = climaAgua.isNotEmpty;
  final motoresAgua = [for (final x in interruptores) if (hayAgua && deAgua(x)) x];
  final otros = [for (final x in interruptores) if (!motoresAgua.contains(x)) x];

  Widget fuego(BuildContext context, HaEntity e) => BotonFuncion(
        texto: e.name,
        icono: Icons.local_fire_department_outlined,
        activo: aparatoEncendido(e),
        alTocar: () => tocarAparato(context, home, e.id),
      );

  return [
    if (luces.isNotEmpty) Funcion('luces', t('fun.luces'), Icons.lightbulb_outline, encendidasDe(luces) > 0, (_) => [PanelLuces(key: ValueKey('luces-${estancia.id}'), home: home, estancia: estancia)]),
    if (hayAgua)
      Funcion('agua', t('fun.agua'), Icons.pool, climaAgua.any((c) => c.state != 'off') || motoresAgua.any(aparatoEncendido), (_) => [
            for (final e in climaAgua) TarjetaClima(key: ValueKey(e.id), home: home, id: e.id),
            if (motoresAgua.isNotEmpty) DeDosEnDos(hijos: [for (final e in motoresAgua) BotonAparato(home: home, e: e)]),
          ]),
    if (cortinas.isNotEmpty) Funcion('cortinas', t('fun.cortinas'), Icons.curtains_outlined, false, (_) => [for (final e in cortinas) MandoCortina(key: ValueKey(e.id), home: home, id: e.id)]),
    if (aire.isNotEmpty || fuegos.isNotEmpty || aires.isNotEmpty)
      Funcion(
        'clima',
        aire.isEmpty && aires.isEmpty ? t('fun.fuego') : t('fun.clima'),
        aire.isEmpty && aires.isEmpty ? Icons.local_fire_department_outlined : Icons.thermostat,
        fuegos.any(aparatoEncendido) || aires.any(aparatoEncendido),
        (context) => [
          for (final e in aire) TarjetaClima(key: ValueKey(e.id), home: home, id: e.id),
          for (final e in aires) TarjetaAire(home: home, id: e.id),
          for (final e in fuegos) fuego(context, e),
        ],
      ),
    if (teles.isNotEmpty || musica.isNotEmpty)
      Funcion('ocio', teles.isNotEmpty ? t('fun.tele') : t('fun.musica'), teles.isNotEmpty ? Icons.tv : Icons.music_note_outlined, teles.any(aparatoEncendido) || musica.any((m) => m.state == 'playing'), (context) => [
            for (final e in teles)
              Row(
                children: [
                  Expanded(
                    child: BotonFuncion(
                      texto: TeleViva.puesto(home, e.id)?.nombre ?? (aparatoEncendido(e) ? t('fun.teleSi') : t('fun.teleNo')),
                      icono: TeleViva.puesto(home, e.id)?.logo ?? Icons.power_settings_new,
                      talla: TeleViva.puesto(home, e.id)?.enLinea ?? 21,
                      activo: aparatoEncendido(e),
                      alTocar: () => tocarAparato(context, home, e.id),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: BotonFuncion(texto: t('viva.mando'), icono: Icons.settings_remote_outlined, alTocar: () => abrirMandoTele(context, home))),
                ],
              ),
            for (final e in musica) DeviceTile(key: ValueKey(e.id), entity: e, home: home),
          ]),
    if (accesos.isNotEmpty || seguridad.isNotEmpty || camaras.isNotEmpty)
      Funcion(
        'puerta',
        accesos.isNotEmpty || seguridad.any((e) => e.domain == 'lock') ? t('fun.puerta') : camaras.isNotEmpty ? t('fun.camaras') : t('fun.seguridad'),
        accesos.isNotEmpty || seguridad.any((e) => e.domain == 'lock') ? Icons.door_front_door_outlined : camaras.isNotEmpty ? Icons.videocam_outlined : Icons.shield_outlined,
        accesos.any((e) => Vivo.i.abierta(e) > .02) || seguridad.any((e) => e.state == 'unlocked'),
        (_) => [
          for (final e in accesos) BarraApertura(key: ValueKey(e.id), home: home, id: e.id),
          if (seguridad.isNotEmpty) DeDosEnDos(hijos: [for (final e in seguridad) BotonSeguridad(home: home, e: e)]),
          for (final e in camaras) CamaraEstancia(key: ValueKey(e.id), home: home, camara: e),
        ],
      ),
    if (otros.isNotEmpty)
      Funcion('mas', t('fun.mas'), otros.length == 1 ? BotonAparato.icono(otros.first) : Icons.more_horiz, otros.any(aparatoEncendido), (_) => [
            DeDosEnDos(hijos: [for (final e in otros) BotonAparato(home: home, e: e)]),
          ]),
  ];
}

/// Los mandos de una estancia grande: una fila de cosas y, debajo, solo la que se ha elegido.
class PanelFunciones extends StatefulWidget {
  const PanelFunciones({super.key, required this.home, required this.vivienda, required this.estancia});

  final HaHome home;
  final Vivienda vivienda;
  final Estancia estancia;

  @override
  State<PanelFunciones> createState() => _PanelFuncionesState();
}

class _PanelFuncionesState extends State<PanelFunciones> {
  String? _elegida;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.home, Vivo.i, AireCaliente.cambios]),
        builder: (context, _) {
          final funciones = funcionesDe(widget.home, widget.vivienda, widget.estancia);
          if (funciones.isEmpty) return const SizedBox.shrink();
          final f = funciones.firstWhere((x) => x.id == _elegida, orElse: () => funciones.first);
          final mandos = f.mandos(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (funciones.length > 1) ...[
                LayoutBuilder(builder: (context, c) => Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final x in funciones)
                      SizedBox(
                        width: c.maxWidth / math.max(4, funciones.length),
                        child: _Pestana(
                          funcion: x,
                          elegida: x.id == f.id,
                          alTocar: () {
                            Tacto.toque();
                            setState(() => _elegida = x.id);
                          },
                        ),
                      ),
                  ],
                )),
                const SizedBox(height: 18),
              ],
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                layoutBuilder: (actual, antes) => Stack(alignment: Alignment.topCenter, children: [...antes, if (actual != null) actual]),
                child: Column(
                  key: ValueKey(f.id),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final (i, m) in mandos.indexed) ...[if (i > 0) const SizedBox(height: 10), m]],
                ),
              ),
            ],
          );
        },
      );
}

class _Pestana extends StatelessWidget {
  const _Pestana({required this.funcion, required this.elegida, required this.alTocar});

  final Funcion funcion;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: elegida,
        child: Pressable(
          label: funcion.nombre,
          onTap: alTocar,
          child: Column(
            children: [
              SizedBox(
                width: 58,
                height: 54,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: elegida ? AureColors.crema : AureColors.panelAlto),
                      child: Icon(funcion.icono, size: 24, color: elegida ? AureColors.negro : AureColors.dorado),
                    ),
                    // Un punto si ahí hay algo en marcha.
                    if (funcion.activa)
                      PositionedDirectional(
                        top: 2,
                        end: 4,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFFFC56B), border: Border.all(color: AureColors.negro, width: 2)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(funcion.nombre, maxLines: 1, style: sans(13.5, weight: FontWeight.w600, color: elegida ? AureColors.crema : AureColors.gris)),
              ),
            ],
          ),
        ),
      );
}

class BotonFuncion extends StatelessWidget {
  const BotonFuncion({super.key, required this.texto, required this.icono, required this.alTocar, this.activo = false, this.talla = 21});

  final String texto;
  final IconData icono;
  final double talla;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Pressable(
        label: texto,
        onTap: alTocar,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: activo ? AureColors.crema : AureColors.panelAlto, borderRadius: BorderRadius.circular(19)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icono, size: talla, color: activo ? AureColors.negro : AureColors.dorado),
              const SizedBox(width: 10),
              Flexible(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(16, weight: FontWeight.w600, color: activo ? AureColors.negro : AureColors.crema))),
            ],
          ),
        ),
      );
}

/// Una cortina: abrir, cerrar y, si se quiere, dejarla a medias.
class MandoCortina extends StatelessWidget {
  const MandoCortina({super.key, required this.home, required this.id});

  final HaHome home;
  final String id;

  @override
  Widget build(BuildContext context) {
    final e = home.entities[id];
    if (e == null) return const SizedBox.shrink();
    final v = Vivo.i.abierta(e);
    void mover(double a) {
      Tacto.encender();
      Vivo.i.mover(home, e, a);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BarraApertura(home: home, id: id),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: BotonFuncion(texto: t('fun.abrir'), icono: Icons.curtains_outlined, activo: v > .98, alTocar: () => mover(1))),
            const SizedBox(width: 10),
            Expanded(child: BotonFuncion(texto: t('fun.cerrar'), icono: Icons.curtains_closed_outlined, activo: v < .02, alTocar: () => mover(0))),
          ],
        ),
      ],
    );
  }
}

/// Ambientes de una estancia: lo que casi siempre se quiere, de un toque.
enum Ambiente {
  todo('amb.todo', Icons.wb_sunny_outlined, .9, .9),
  normal('amb.normal', Icons.wb_twilight, .55, 0),
  suave('amb.suave', Icons.nights_stay_outlined, .2, 0),
  nada('amb.nada', Icons.power_settings_new, 0, 0);

  const Ambiente(this.clave, this.icono, this.decorativas, this.generales);

  final String clave;
  final IconData icono;

  /// Lámparas, tiras y rincones.
  final double decorativas;

  /// Techo y focos: solo hacen falta para ver bien.
  final double generales;

  static final _general = RegExp(r'techo|ceiling|plaf|foco|spot|downlight|general');

  static bool esGeneral(HaEntity l) => _general.hasMatch('${l.id} ${l.name}'.toLowerCase());

  Map<HaEntity, double> para(List<HaEntity> luces) {
    // Si solo hay luz de techo, esa hace de todo.
    final solo = luces.every(esGeneral);
    return {for (final l in luces) l: !solo && esGeneral(l) ? generales : decorativas};
  }

  static Ambiente? puesto(List<HaEntity> luces) {
    for (final a in [nada, todo, normal, suave]) {
      if (a.para(luces).entries.every((x) => (Vivo.i.nivel(x.key) - x.value).abs() < .03)) return a;
    }
    return null;
  }
}

/// Las luces de la estancia: un ambiente, cuánta luz y, para quien quiera, el color y cada una por separado.
class PanelLuces extends StatefulWidget {
  const PanelLuces({super.key, required this.home, required this.estancia});

  final HaHome home;
  final Estancia estancia;

  @override
  State<PanelLuces> createState() => _PanelLucesState();
}

class _PanelLucesState extends State<PanelLuces> {
  bool _color = false;

  @override
  Widget build(BuildContext context) {
    final home = widget.home, luces = lucesDe(home, widget.estancia);
    final puesto = Ambiente.puesto(luces);
    // Donde hay agua, el color es el del agua: el resto se queda como está.
    final deAgua = {for (final c in widget.estancia.luces) if (c.agua) c.entidad};
    final agua = [for (final l in luces) if (deAgua.contains(l.id) && luzConColor(l)) l];
    final conColor = agua.isNotEmpty ? agua : [for (final l in luces) if (luzConColor(l)) l];
    final tocan = conColor.any(Vivo.i.encendida) ? conColor.where(Vivo.i.encendida).toList() : conColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (luces.length > 1) ...[
          Row(
            children: [
              for (final (i, a) in Ambiente.values.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _BotonAmbiente(
                    ambiente: a,
                    puesto: puesto == a,
                    alTocar: () {
                      Tacto.encender();
                      a.para(luces).forEach((l, v) {
                        if ((Vivo.i.nivel(l) - v).abs() > .004) Vivo.i.brillo(home, l, v);
                      });
                    },
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
        ],
        BarraIntensidad(home: home, luces: luces),
        const SizedBox(height: 10),
        Row(
          children: [
            if (conColor.isNotEmpty)
              Expanded(
                child: _Discreto(
                  texto: agua.isNotEmpty ? t('luces.colorAgua') : t('luces.color'),
                  icono: Icons.palette_outlined,
                  abierto: _color,
                  alTocar: () => setState(() => _color = !_color),
                ),
              ),
            if (conColor.isNotEmpty && luces.length > 1) const SizedBox(width: 10),
            if (luces.length > 1)
              Expanded(
                child: _Discreto(
                  texto: t('luces.unaAUna'),
                  icono: Icons.tune,
                  alTocar: () => abrirLuces(context, home, widget.estancia),
                ),
              ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _color && conColor.isNotEmpty
              ? Padding(padding: const EdgeInsets.only(top: 12), child: ColoresLuz(home: home, luces: tocan))
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

class _BotonAmbiente extends StatelessWidget {
  const _BotonAmbiente({required this.ambiente, required this.puesto, required this.alTocar});

  final Ambiente ambiente;
  final bool puesto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: puesto,
        child: Pressable(
          label: t(ambiente.clave),
          onTap: alTocar,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            height: 84,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(color: puesto ? AureColors.crema : AureColors.panelAlto, borderRadius: BorderRadius.circular(20)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(ambiente.icono, size: 25, color: puesto ? AureColors.negro : AureColors.dorado),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(t(ambiente.clave), maxLines: 1, style: sans(14.5, weight: FontWeight.w700, color: puesto ? AureColors.negro : AureColors.crema)),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Más o menos luz en toda la estancia, sin perder el equilibrio entre unas y otras.
class BarraIntensidad extends StatefulWidget {
  const BarraIntensidad({super.key, required this.home, required this.luces});

  final HaHome home;
  final List<HaEntity> luces;

  @override
  State<BarraIntensidad> createState() => _BarraIntensidadState();
}

class _BarraIntensidadState extends State<BarraIntensidad> {
  Map<String, double>? _antes;

  double _media(Iterable<double> v) => v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;

  void _mover(double v, bool fin) {
    final on = [for (final l in widget.luces) if (Vivo.i.encendida(l)) l];
    final base = _antes ??= {for (final l in on.isEmpty ? widget.luces : on) l.id: on.isEmpty ? .5 : Vivo.i.nivel(l)};
    final media = math.max(.02, _media(base.values));
    for (final l in widget.luces) {
      final b = base[l.id];
      if (b != null) Vivo.i.brillo(widget.home, l, v < .03 ? 0 : (b * v / media).clamp(.03, 1.0), fin: fin);
    }
    if (fin) _antes = null;
  }

  @override
  Widget build(BuildContext context) {
    final on = [for (final l in widget.luces) if (Vivo.i.encendida(l)) l];
    final v = _media([for (final l in on) Vivo.i.nivel(l)]);
    return BarraAncha(
      etiqueta: t('luces.intensidad'),
      valor: v,
      texto: on.isEmpty ? t('viva.apagado') : '${(v * 100).round()} %',
      icono: Icons.brightness_6_outlined,
      color: on.isEmpty ? AureColors.dorado : Vivo.i.color(on.first),
      alTocar: () {
        Tacto.encender();
        for (final l in widget.luces) {
          if (Vivo.i.encendida(l) == on.isNotEmpty) Vivo.i.alternar(widget.home, l);
        }
      },
      alMover: _mover,
    );
  }
}

class _Discreto extends StatelessWidget {
  const _Discreto({required this.texto, required this.icono, required this.alTocar, this.abierto});

  final String texto;
  final IconData icono;
  final bool? abierto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Pressable(
        label: texto,
        onTap: () {
          Tacto.toque();
          alTocar();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(25),
            border: Border.all(color: abierto == true ? AureColors.dorado : const Color(0x33F4EEE3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icono, size: 19, color: AureColors.dorado),
              const SizedBox(width: 9),
              Flexible(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(15, weight: FontWeight.w600))),
            ],
          ),
        ),
      );
}

/// Todas las luces de la estancia en una lista: se enciende cada una y, al tocarla, se abre la suya.
void abrirLuces(BuildContext context, HaHome home, Estancia estancia) {
  String? abierta;
  abrirHoja<void>(context, builder: (hoja) {
    return StatefulBuilder(
      builder: (context, cambiar) => ListenableBuilder(
        listenable: Listenable.merge([home, Vivo.i]),
        builder: (context, _) {
          final luces = lucesDe(home, estancia);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AsaHoja(),
              const SizedBox(height: 4),
              Text(estancia.nombre, textAlign: TextAlign.center, style: serif(27)),
              Text(t('luces.deN', {'a': '${encendidasDe(luces)}', 'n': '${luces.length}'}), textAlign: TextAlign.center, style: sans(14, color: AureColors.gris)),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
                  children: [
                    for (final l in luces)
                      _FilaLuz(
                        key: ValueKey(l.id),
                        home: home,
                        luz: l,
                        abierta: abierta == l.id,
                        alAbrir: () => cambiar(() => abierta = abierta == l.id ? null : l.id),
                      ),
                    const SizedBox(height: 10),
                    EncenderApagar(home: home, luces: () => lucesDe(home, estancia), pequeno: true),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  });
}

class _FilaLuz extends StatefulWidget {
  const _FilaLuz({super.key, required this.home, required this.luz, required this.abierta, required this.alAbrir});

  final HaHome home;
  final HaEntity luz;
  final bool abierta;
  final VoidCallback alAbrir;

  @override
  State<_FilaLuz> createState() => _FilaLuzState();
}

class _FilaLuzState extends State<_FilaLuz> {
  bool _focos = false;

  @override
  Widget build(BuildContext context) {
    final luz = widget.luz, home = widget.home;
    final v = Vivo.i.nivel(luz), si = Vivo.i.encendida(luz);
    final focos = focosDe(home, luz);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: AureColors.panelAlto, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 66,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    expanded: widget.abierta,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        Tacto.toque();
                        widget.alAbrir();
                      },
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 18),
                        child: Row(
                          children: [
                            SinFiltroAcento(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 240),
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: si ? Vivo.i.color(luz) : const Color(0x22FFFFFF),
                                  boxShadow: si ? [BoxShadow(color: Vivo.i.color(luz).withValues(alpha: .55), blurRadius: 9)] : const [],
                                ),
                              ),
                            ),
                            const SizedBox(width: 15),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(luz.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(16.5, weight: FontWeight.w600)),
                                  Text(si ? '${(v * 100).round()} %' : t('viva.apagada'), style: sans(13.5, color: AureColors.gris)),
                                ],
                              ),
                            ),
                            AnimatedRotation(
                              duration: const Duration(milliseconds: 240),
                              turns: widget.abierta ? .5 : 0,
                              child: const Icon(Icons.expand_more, size: 22, color: AureColors.gris),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  label: luz.name,
                  child: Switch(
                    value: si,
                    onChanged: (_) => tocarAparato(context, home, luz.id),
                    activeThumbColor: AureColors.negro,
                    activeTrackColor: AureColors.dorado,
                    inactiveThumbColor: AureColors.gris,
                    inactiveTrackColor: const Color(0xFF2B292E),
                    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
                  ),
                ),
                const SizedBox(width: 10),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !widget.abierta
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BarraIntensidad(home: home, luces: [luz]),
                        if (luzConColor(luz)) ...[const SizedBox(height: 10), ColoresLuz(home: home, luces: [luz])],
                        if (focos.length > 1) ...[
                          const SizedBox(height: 6),
                          _Discreto(
                            texto: t('luces.focoAFoco', {'n': '${focos.length}'}),
                            icono: Icons.grid_view_rounded,
                            abierto: _focos,
                            alTocar: () => setState(() => _focos = !_focos),
                          ),
                          if (_focos) ...[const SizedBox(height: 10), RejillaLuces(home: home, luces: focos)],
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
