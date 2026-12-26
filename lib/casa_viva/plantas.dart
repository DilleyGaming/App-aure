import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/device_tile.dart';
import '../widgets/hoja.dart';
import 'casa_viva_view.dart';
import 'estancia_viva.dart';
import 'luces_casa.dart';
import 'mandos.dart';
import 'vivienda.dart';
import 'vivo.dart';

/// Aparatos encendidos de una estancia (las luces, la tele, el fuego…).
List<HaEntity> encendidosEn(HaHome home, Estancia e) => [
      for (final c in e.mandos)
        if (aparatoEncendido(home.entities[c.entidad])) home.entities[c.entidad]!,
    ];

Future<void> apagarEstancias(HaHome home, List<Estancia> estancias) async {
  final porDominio = <String, List<String>>{};
  for (final e in estancias) {
    for (final a in encendidosEn(home, e)) {
      porDominio.putIfAbsent(a.domain, () => []).add(a.id);
    }
  }
  await Future.wait([for (final d in porDominio.entries) home.service(d.key, 'turn_off', {'entity_id': d.value})]);
}

/// El único botón para moverse por una casa grande: abre su plano.
class BotonCasa extends StatelessWidget {
  const BotonCasa({super.key, required this.home, required this.vivienda, required this.estancia, this.sobreImagen = false});

  final HaHome home;
  final Vivienda vivienda;
  final Estancia estancia;
  final bool sobreImagen;

  @override
  Widget build(BuildContext context) {
    unawaited(Capas.i.adelantar(vivienda));
    return Pressable(
        label: t('plano.cambiar'),
        onTap: () {
          Tacto.toque();
          abrirCasa(context, home, vivienda);
        },
        child: Container(
          height: 56,
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 14, 0),
          decoration: BoxDecoration(
            color: sobreImagen ? const Color(0xB816151A) : AureColors.panel,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: const Color(0x66D4B57A)),
          ),
          child: Row(
            children: [
              CorteCasa(plantas: vivienda.plantas, activa: estancia.planta, tamano: 26),
              const SizedBox(width: 13),
              Expanded(
                child: Text(t('plano.titulo'), maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(16, weight: FontWeight.w600)),
              ),
              Text(Vivienda.nombrePlanta(estancia.planta ?? ''), style: sans(14, color: AureColors.gris)),
              const SizedBox(width: 6),
              const Icon(Icons.expand_more, size: 21, color: AureColors.dorado),
            ],
          ),
        ),
      );
  }
}

/// La casa cortada por la mitad, con la planta que toca en dorado: se entiende sin leer.
class CorteCasa extends StatelessWidget {
  const CorteCasa({super.key, required this.plantas, required this.activa, this.tamano = 30});

  final List<String> plantas;
  final String? activa;
  final double tamano;

  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: tamano, child: CustomPaint(painter: _PintaCorte(plantas, activa)));
}

class _PintaCorte extends CustomPainter {
  _PintaCorte(this.plantas, this.activa);

  final List<String> plantas;
  final String? activa;

  @override
  void paint(Canvas canvas, Size s) {
    final dentro = [for (final p in plantas) if (p != 'exterior') p];
    final fuera = activa == 'exterior';
    final apagado = Paint()..color = const Color(0x4DF4EEE3), vivo = Paint()..color = AureColors.dorado;
    final tejado = s.height * .24, w = s.width * .7, x = (s.width - w) / 2;
    canvas.drawPath(
      Path()
        ..moveTo(x - s.width * .03, tejado)
        ..lineTo(s.width / 2, 0)
        ..lineTo(x + w + s.width * .03, tejado)
        ..close(),
      apagado,
    );
    final alto = (s.height - tejado) / math.max(1, dentro.length);
    var suelo = s.height;
    for (final (i, p) in dentro.indexed) {
      final y = tejado + alto * i + 1.2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, alto - 1.2), const Radius.circular(1)), p == activa ? vivo : apagado);
      if (p == 'sotano') suelo = y - .75;
    }
    // El suelo del jardín: dorado cuando se está fuera.
    final linea = Paint()
      ..color = fuera ? AureColors.dorado : const Color(0x4DF4EEE3)
      ..strokeWidth = fuera ? 3 : 1.4
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(1, suelo), Offset(x - 2.5, suelo), linea)
      ..drawLine(Offset(x + w + 2.5, suelo), Offset(s.width - 1, suelo), linea);
  }

  @override
  bool shouldRepaint(_PintaCorte v) => v.activa != activa || v.plantas != plantas;
}

/// El plano de la casa en una hoja: se elige la estancia y se cierra solo.
void abrirCasa(BuildContext context, HaHome home, Vivienda vivienda, {bool buscando = false}) {
  abrirHoja<void>(
    context,
    builder: (hoja) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(hoja).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AsaHoja(),
          Flexible(
            child: PlanoCasa(
              home: home,
              vivienda: vivienda,
              buscando: buscando,
              alElegir: (e) {
                estanciaVista.value = e.id;
                Navigator.of(hoja).pop();
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// Toda la casa en una pantalla: las luces de golpe arriba y, debajo, sus plantas. Solo hay una abierta.
class PlanoCasa extends StatefulWidget {
  const PlanoCasa({super.key, required this.home, required this.vivienda, required this.alElegir, this.buscando = false, this.margen = const EdgeInsets.fromLTRB(20, 4, 20, 22)});

  final HaHome home;
  final Vivienda vivienda;
  final ValueChanged<Estancia> alElegir;
  final bool buscando;
  final EdgeInsets margen;

  @override
  State<PlanoCasa> createState() => _PlanoCasaState();
}

class _PlanoCasaState extends State<PlanoCasa> {
  late bool _buscando = widget.buscando;
  String _texto = '';
  late String? _abierta = _actual.planta;

  List<Estancia> get _todas => widget.vivienda.visibles(widget.home);
  Estancia get _actual => _todas.firstWhere((e) => e.id == estanciaVista.value, orElse: () => _todas.first);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.home, Vivo.i, estanciaVista]),
        builder: (context, _) => ListView(
          shrinkWrap: true,
          padding: widget.margen,
          children: [
            _cabecera(),
            const SizedBox(height: 14),
            if (_buscando) ..._resultados(context) else ..._plano(),
          ],
        ),
      );

  Widget _cabecera() {
    final luces = lucesDeCasa(widget.home);
    if (_buscando) {
      return Row(
        children: [
          Expanded(
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _texto = v),
              style: sans(17),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: t('villa.buscarPista'),
                hintStyle: sans(16, color: AureColors.grisOscuro),
                prefixIcon: const Icon(Icons.search, color: AureColors.dorado),
                filled: true,
                fillColor: AureColors.panelAlto,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
              ),
            ),
          ),
          IconButton(
            tooltip: t('comun.cerrar'),
            onPressed: () => setState(() {
              _buscando = false;
              _texto = '';
            }),
            icon: const Icon(Icons.close, color: AureColors.gris),
          ),
        ],
      );
    }
    return Row(
      children: [
        const SizedBox(width: 48),
        Expanded(
          child: Column(
            children: [
              Text(t('plano.titulo'), textAlign: TextAlign.center, style: serif(28)),
              const SizedBox(height: 2),
              Text(cuantasLuces(encendidasDe(luces)), textAlign: TextAlign.center, style: sans(14, color: AureColors.gris)),
            ],
          ),
        ),
        SizedBox(
          width: 48,
          child: IconButton(
            tooltip: t('villa.buscar'),
            onPressed: () => setState(() => _buscando = true),
            icon: const Icon(Icons.search, color: AureColors.dorado),
          ),
        ),
      ],
    );
  }

  List<Widget> _plano() => [
        EncenderApagar(home: widget.home, luces: () => lucesDeCasa(widget.home)),
        const SizedBox(height: 14),
        for (final p in widget.vivienda.plantas)
          if (_todas.any((e) => e.planta == p)) _planta(p, [for (final e in _todas) if (e.planta == p) e]),
      ];

  Widget _planta(String p, List<Estancia> suyas) {
    final abierta = _abierta == p;
    List<HaEntity> luces() => [for (final e in suyas) ...lucesDe(widget.home, e)];
    final n = encendidasDe(luces());
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: abierta ? AureColors.panelAlto : Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: abierta ? const Color(0x33D4B57A) : const Color(0x1FF4EEE3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: abierta,
            child: Pressable(
              label: '${Vivienda.nombrePlanta(p)}, ${cuantasLuces(n)}',
              onTap: () {
                Tacto.toque();
                setState(() => _abierta = abierta ? null : p);
              },
              child: SizedBox(
                height: 62,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 14, 0),
                  child: Row(
                    children: [
                      CorteCasa(plantas: widget.vivienda.plantas, activa: p, tamano: 30),
                      const SizedBox(width: 15),
                      Expanded(child: Text(Vivienda.nombrePlanta(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: serif(21))),
                      if (n > 0) ...[
                        const Icon(Icons.lightbulb, size: 15, color: Color(0xFFFFD48A)),
                        const SizedBox(width: 5),
                        Text('$n', style: sans(15, weight: FontWeight.w600, color: const Color(0xFFE0D5C4))),
                        const SizedBox(width: 10),
                      ],
                      AnimatedRotation(
                        duration: const Duration(milliseconds: 260),
                        turns: abierta ? .5 : 0,
                        child: const Icon(Icons.expand_more, color: AureColors.gris),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !abierta
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LayoutBuilder(builder: (context, c) {
                          final columnas = c.maxWidth > 560 ? 4 : (suyas.length <= 4 ? 2 : 3);
                          final ancho = (c.maxWidth - 10 * (columnas - 1)) / columnas;
                          return Wrap(
                            spacing: 10,
                            runSpacing: 12,
                            alignment: WrapAlignment.center,
                            children: [for (final e in suyas) SizedBox(width: ancho, child: _ficha(e, columnas == 2 ? ancho * .66 : ancho * .8))],
                          );
                        }),
                        const SizedBox(height: 14),
                        EncenderApagar(home: widget.home, luces: luces, pequeno: true, corto: true),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _ficha(Estancia e, double alto) {
    final aqui = e.id == _actual.id;
    final luz = encendidosEn(widget.home, e).isNotEmpty;
    return Pressable(
      label: e.nombre,
      onTap: () {
        Tacto.toque();
        widget.alElegir(e);
      },
      child: Column(
        children: [
          Container(
            height: alto,
            padding: EdgeInsets.all(aqui ? 3 : 0),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(17), border: Border.all(color: aqui ? AureColors.crema : Colors.transparent, width: 2)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(aqui ? 12 : 15),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFF242228)),
                  EstanciaViva(home: widget.home, estancia: e, mini: true),
                  if (luz)
                    PositionedDirectional(
                      top: 8,
                      start: 8,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFFD48A), boxShadow: [BoxShadow(color: Color(0xCCFFB347), blurRadius: 6)]),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(e.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: sans(14, weight: FontWeight.w600, color: aqui ? AureColors.crema : const Color(0xFFCFC5B5))),
        ],
      ),
    );
  }

  List<Widget> _resultados(BuildContext context) {
    final q = _llano(_texto.trim());
    final estancias = [
      for (final e in _todas)
        if (q.isEmpty || _llano('${e.nombre} ${Vivienda.nombrePlanta(e.planta ?? '')}').contains(q)) e,
    ];
    final aparatos = q.length < 2
        ? const <HaEntity>[]
        : [for (final d in widget.home.devices) if (_llano('${d.name} ${widget.home.areaName(widget.home.areaOf(d.id)) ?? ''}').contains(q)) d].take(12).toList();
    return [
      for (final e in estancias)
        Pressable(
          label: e.nombre,
          onTap: () => widget.alElegir(e),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 68, height: 48, child: EstanciaViva(home: widget.home, estancia: e, mini: true))),
                const SizedBox(width: 14),
                Expanded(child: Text(e.nombre, style: sans(16, weight: FontWeight.w600))),
                Text(Vivienda.nombrePlanta(e.planta ?? ''), style: sans(14, color: AureColors.gris)),
              ],
            ),
          ),
        ),
      if (aparatos.isNotEmpty) const SizedBox(height: 10),
      for (final d in aparatos)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DeviceTile(key: ValueKey('buscar-${d.id}'), entity: d, home: widget.home),
        ),
      if (estancias.isEmpty && aparatos.isEmpty)
        Padding(padding: const EdgeInsets.symmetric(vertical: 26), child: Text(t('villa.nada'), textAlign: TextAlign.center, style: sans(15, color: AureColors.gris))),
    ];
  }
}

String _llano(String s) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñç', a = 'aaaaeeeeiiiioooouuuunc';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = de.indexOf(c);
    b.write(i < 0 ? c : a[i]);
  }
  return b.toString();
}
