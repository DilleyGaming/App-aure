import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../i18n.dart';
import '../screens/compra.dart';
import '../theme.dart';
import '../utils.dart';
import 'common.dart';
import 'tiempo.dart';

/// Además de decirlo, Auré lo enseña: el tiempo con su previsión, tu agenda o la lista
/// de la compra aparecen como una tarjeta debajo de la respuesta.
class TarjetaRespuesta extends StatefulWidget {
  const TarjetaRespuesta({super.key, required this.home, required this.frase});

  final HaHome home;
  final String frase;

  /// ¿Esta frase merece tarjeta?
  static String? tipo(String frase) {
    final f = frase.toLowerCase();
    if (RegExp(r'lista de la compra|a la lista|en la lista|la compra').hasMatch(f)) return 'compra';
    if (RegExp(r'agenda|calendario|qué tengo (hoy|mañana)|que tengo (hoy|mañana)|mis citas|alguna cita|planes (de )?(hoy|mañana)').hasMatch(f)) {
      return 'agenda';
    }
    if (RegExp(r'\btiempo\b|llover|lluvia|llueve|previsi[óo]n|pron[óo]stico|paraguas|qu[ée] temperatura (hace|har[áa])|calor (hace|har[áa])|fr[íi]o (hace|har[áa])|va a hacer')
            .hasMatch(f) &&
        !RegExp(r'cu[áa]nto tiempo|temporizador|minutos').hasMatch(f)) {
      return 'tiempo';
    }
    return null;
  }

  @override
  State<TarjetaRespuesta> createState() => _TarjetaRespuestaState();
}

class _Dia {
  const _Dia(this.fecha, this.estado, this.max, this.min, this.lluvia);

  final DateTime fecha;
  final String estado;
  final double? max;
  final double? min;
  final int? lluvia;
}

class _TarjetaRespuestaState extends State<TarjetaRespuesta> {
  String? _tipo;
  List<_Dia> _dias = [];
  List<Evento> _eventos = [];
  List<String> _compra = [];
  bool _listo = false;

  @override
  void initState() {
    super.initState();
    _tipo = TarjetaRespuesta.tipo(widget.frase);
    _cargar();
  }

  Future<void> _cargar() async {
    final home = widget.home;
    try {
      switch (_tipo) {
        case 'tiempo':
          final tiempo = home.tiempo;
          if (tiempo == null) break;
          final r = await home.accionConRespuesta('weather', 'get_forecasts',
              datos: {'type': 'daily'}, objetivo: {'entity_id': tiempo.id});
          final lista = (r?[tiempo.id] as Map?)?['forecast'] as List? ?? const [];
          _dias = [
            for (final x in lista.take(5))
              if (x is Map)
                _Dia(
                  DateTime.tryParse(x['datetime']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
                  x['condition']?.toString() ?? '',
                  (x['temperature'] as num?)?.toDouble(),
                  (x['templow'] as num?)?.toDouble(),
                  (x['precipitation_probability'] as num?)?.round(),
                ),
          ];
        case 'agenda':
          _eventos = await home.eventosHoy();
        case 'compra':
          final r = await home.pedirWs({'type': 'todo/item/list', 'entity_id': ListaCompra.entidad});
          final items = r is Map ? (r['items'] as List? ?? const []) : const [];
          _compra = [
            for (final x in items)
              if (x is Map && x['status'] != 'completed') x['summary']?.toString() ?? '',
          ];
      }
    } catch (_) {}
    if (mounted) setState(() => _listo = true);
  }

  static const _diasCortos = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

  @override
  Widget build(BuildContext context) {
    if (_tipo == null || !_listo) return const SizedBox.shrink();
    final Widget? cuerpo = switch (_tipo) {
      'tiempo' => _dias.isEmpty ? null : _tiempo(),
      'agenda' => _agenda(),
      'compra' => _listaCompra(),
      _ => null,
    };
    if (cuerpo == null) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 14 * (1 - v)), child: child),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          decoration: aureCard(radius: 22),
          child: cuerpo,
        ),
      ),
    );
  }

  Widget _tiempo() {
    final ahora = tiempoFuera(widget.home);
    final hoy = _dias.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(iconoTiempo(widget.home.tiempo?.state ?? hoy.estado), color: AureColors.dorado, size: 38),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(ahora?.$2 ?? '—', style: serif(34)),
                  Text(ahora?.$3 ?? '', style: sans(13, color: AureColors.gris)),
                ],
              ),
            ),
            if (hoy.max != null && hoy.min != null)
              Text('${grados(hoy.max!)}° / ${grados(hoy.min!)}°', style: sans(15, color: AureColors.doradoClaro)),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final d in _dias)
              Column(
                children: [
                  Text(_diasCortos[d.fecha.weekday - 1], style: sans(12, color: AureColors.gris)),
                  const SizedBox(height: 6),
                  Icon(iconoTiempo(d.estado), size: 22, color: AureColors.crema),
                  const SizedBox(height: 6),
                  Text(d.max == null ? '—' : '${grados(d.max!)}°', style: sans(14)),
                  Text(d.min == null ? '' : '${grados(d.min!)}°', style: sans(12, color: AureColors.grisOscuro)),
                  if ((d.lluvia ?? 0) >= 30)
                    Text('${d.lluvia}%', style: sans(11, color: AureColors.doradoClaro)),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _agenda() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t('tarjeta.hoy'), style: sans(13, color: AureColors.gris)),
        const SizedBox(height: 10),
        if (_eventos.isEmpty)
          Text(t('tarjeta.sinPlanes'), style: sans(15))
        else
          for (final e in _eventos.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 58,
                    child: Text(
                      e.todoElDia ? t('tarjeta.todoElDia') : hora(e.inicio),
                      style: sans(14, color: AureColors.doradoClaro),
                    ),
                  ),
                  Expanded(child: Text(e.titulo, style: sans(15), maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
      ],
    );
  }

  Widget _listaCompra() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.shopping_basket_outlined, color: AureColors.dorado, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(t('compra.titulo'), style: sans(15, weight: FontWeight.w500))),
            Text('${_compra.length}', style: sans(14, color: AureColors.gris)),
          ],
        ),
        const SizedBox(height: 10),
        if (_compra.isEmpty)
          Text(t('compra.vacia'), style: sans(14, color: AureColors.gris))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in _compra.take(10))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AureColors.linea),
                  ),
                  child: Text(c, style: sans(14)),
                ),
            ],
          ),
        const SizedBox(height: 12),
        Pressable(
          label: t('tarjeta.verLista'),
          onTap: () => abrirListaCompra(context, widget.home),
          child: Text(t('tarjeta.verLista'), style: sans(14, color: AureColors.dorado)),
        ),
      ],
    );
  }
}
