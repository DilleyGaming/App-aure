import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../i18n.dart';
import '../permisos.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/permiso_card.dart';

/// Servicios: lo que Auré pide fuera de casa (transporte, comida, compras) a través de Haspeer.
/// Pendiente de confirmar, pedidos en marcha, gasto del mes, historial y límites.
Future<void> abrirServicios(BuildContext context, HaHome home) {
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Servicios(home: home)));
}

class Servicios extends StatefulWidget {
  const Servicios({super.key, required this.home});

  final HaHome home;

  @override
  State<Servicios> createState() => _ServiciosState();
}

class _ServiciosState extends State<Servicios> {
  late Future<List<Gasto>> _gastos = PermisosStore.i.historialGastos();

  @override
  void initState() {
    super.initState();
    PermisosStore.i.pedirServicios();
  }
  Limites? _limites;
  bool _cambiado = false;
  bool _guardando = false;

  static const _iconos = {
    'transporte': Icons.local_taxi_outlined,
    'comida': Icons.restaurant_outlined,
    'supermercado': Icons.shopping_cart_outlined,
    'compras': Icons.shopping_bag_outlined,
    'otros': Icons.more_horiz,
  };

  String _euros(double v) => v == v.roundToDouble() ? '${v.round()} €' : '${v.toStringAsFixed(2)} €';

  Future<void> _guardar() async {
    final l = _limites;
    if (l == null) return;
    setState(() => _guardando = true);
    Tacto.confirmar();
    await PermisosStore.i.guardarLimites(l);
    if (!mounted) return;
    setState(() {
      _guardando = false;
      _cambiado = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: AureColors.panel,
      content: Text(t('serv.guardados'), style: sans(14)),
    ));
  }

  Widget _titulo(String texto) => Padding(
        padding: const EdgeInsets.only(top: 30, bottom: 12),
        child: Text(texto.toUpperCase(), style: sans(12, color: AureColors.dorado).copyWith(letterSpacing: 2)),
      );

  Widget _paso(String etiqueta, VoidCallback alPulsar, IconData icono) => Pressable(
        label: etiqueta,
        onTap: () {
          Tacto.toque();
          alPulsar();
        },
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AureColors.linea)),
          child: Icon(icono, size: 18, color: AureColors.crema),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final home = widget.home;
    return Scaffold(
      backgroundColor: AureColors.negro,
      appBar: AppBar(
        backgroundColor: AureColors.negro,
        surfaceTintColor: Colors.transparent,
        title: Text(t('serv.titulo'), style: serif(26)),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([PermisosStore.i, home]),
        builder: (context, _) {
          final st = PermisosStore.i;
          _limites ??= st.limites;
          final l = _limites!;
          final gasto = st.gastoMes;
          return Stack(
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(22, 4, 22, 140),
                    children: [
                      Text(t('serv.explica'), style: sans(14, color: AureColors.gris).copyWith(height: 1.5)),

                      // Pendiente de confirmar
                      if (st.pendientes.isNotEmpty) ...[
                        _titulo(t('serv.pendiente')),
                        for (final p in st.pendientes)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                            decoration: aureCard(active: true, radius: 18),
                            child: Row(
                              children: [
                                Icon(_iconos[p.categoria] ?? Icons.help_outline, color: AureColors.dorado),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(p.titulo, style: sans(15, weight: FontWeight.w500)),
                                      if (p.proveedor.isNotEmpty || p.hora.isNotEmpty)
                                        Text([p.proveedor, p.hora].where((x) => x.isNotEmpty).join(' · '),
                                            style: sans(13, color: AureColors.gris)),
                                    ],
                                  ),
                                ),
                                if (p.importe.isNotEmpty) Text(p.importe, style: serif(18, color: AureColors.doradoClaro)),
                              ],
                            ),
                          ),
                      ],

                      // Pedidos en marcha
                      if (st.pedidos.isNotEmpty) ...[
                        _titulo(t('serv.enMarcha')),
                        for (final p in st.pedidos.values)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                            decoration: aureCard(radius: 18),
                            child: Row(
                              children: [
                                const Icon(Icons.route_outlined, color: AureColors.dorado),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(p.titulo.isEmpty ? p.proveedor : p.titulo, style: sans(15, weight: FontWeight.w500)),
                                      Text(
                                        [
                                          t('serv.estado.${p.estado}') == 'serv.estado.${p.estado}' ? p.estado : t('serv.estado.${p.estado}'),
                                          if (p.conductor.isNotEmpty) p.conductor,
                                          if (p.matricula.isNotEmpty) p.matricula,
                                        ].join(' · '),
                                        style: sans(13, color: AureColors.gris),
                                      ),
                                    ],
                                  ),
                                ),
                                if (p.llegada.isNotEmpty) Text(p.llegada, style: serif(18, color: AureColors.doradoClaro)),
                              ],
                            ),
                          ),
                      ],

                      // Este mes
                      _titulo(t('serv.esteMes')),
                      Container(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        decoration: aureCard(radius: 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(_euros(gasto), style: serif(34)),
                                const SizedBox(width: 10),
                                if (l.mes > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: Text(t('serv.deTope', {'t': _euros(l.mes)}), style: sans(14, color: AureColors.gris)),
                                  ),
                              ],
                            ),
                            if (l.mes > 0) ...[
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: (gasto / l.mes).clamp(0.0, 1.0),
                                  minHeight: 6,
                                  color: AureColors.dorado,
                                  backgroundColor: AureColors.linea,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // Historial
                      _titulo(t('serv.historial')),
                      FutureBuilder<List<Gasto>>(
                        future: _gastos,
                        builder: (context, snap) {
                          final lista = snap.data ?? const <Gasto>[];
                          if (snap.connectionState != ConnectionState.done) {
                            return const Padding(
                              padding: EdgeInsets.all(12),
                              child: Center(child: CircularProgressIndicator(color: AureColors.dorado, strokeWidth: 2)),
                            );
                          }
                          if (lista.isEmpty) return Text(t('serv.sinHistorial'), style: sans(14, color: AureColors.grisOscuro));
                          return Column(
                            children: [
                              for (final g in lista.take(30))
                                Container(
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AureColors.linea))),
                                  child: Row(
                                    children: [
                                      Icon(_iconos[g.categoria] ?? Icons.receipt_long_outlined,
                                          size: 20, color: g.aprobado ? AureColors.dorado : AureColors.grisOscuro),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(g.titulo, style: sans(15), maxLines: 1, overflow: TextOverflow.ellipsis),
                                            Text(
                                              '${g.aprobado ? t('perm.aprobado') : t('perm.rechazado')}'
                                              '${g.quien.isNotEmpty ? ' · ${g.quien}' : ''} · '
                                              '${g.cuando.day}/${g.cuando.month} ${g.cuando.hour.toString().padLeft(2, '0')}:${g.cuando.minute.toString().padLeft(2, '0')}',
                                              style: sans(12, color: AureColors.grisOscuro),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (g.euros > 0)
                                        Text(_euros(g.euros),
                                            style: sans(15, color: g.aprobado ? AureColors.crema : AureColors.grisOscuro)),
                                    ],
                                  ),
                                ),
                            ],
                          );
                        },
                      ),

                      // Límites y permisos (solo el propietario)
                      if (home.esAdmin) ...[
                        _titulo(t('serv.limites')),
                        Text(t('serv.limitesExplica'), style: sans(13, color: AureColors.gris).copyWith(height: 1.5)),
                        const SizedBox(height: 12),
                        for (final c in Limites.categorias.where((c) => c != 'otros'))
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                            decoration: aureCard(radius: 16),
                            child: Row(
                              children: [
                                Icon(_iconos[c], color: AureColors.dorado, size: 20),
                                const SizedBox(width: 12),
                                Expanded(child: Text(t('serv.cat.$c'), style: sans(15))),
                                _paso(t('serv.menos'), () {
                                  setState(() {
                                    l.porCategoria[c] = ((l.porCategoria[c] ?? 0) - 5).clamp(0, 500).toDouble();
                                    _cambiado = true;
                                  });
                                }, Icons.remove),
                                SizedBox(
                                  width: 92,
                                  child: Text(
                                    (l.porCategoria[c] ?? 0) == 0 ? t('serv.siemprePreguntar') : t('serv.hasta', {'e': _euros(l.porCategoria[c]!)}),
                                    textAlign: TextAlign.center,
                                    style: sans(13, color: AureColors.doradoClaro),
                                  ),
                                ),
                                _paso(t('serv.mas'), () {
                                  setState(() {
                                    l.porCategoria[c] = ((l.porCategoria[c] ?? 0) + 5).clamp(0, 500).toDouble();
                                    _cambiado = true;
                                  });
                                }, Icons.add),
                              ],
                            ),
                          ),
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                          decoration: aureCard(radius: 16),
                          child: Row(
                            children: [
                              const Icon(Icons.calendar_month_outlined, color: AureColors.dorado, size: 20),
                              const SizedBox(width: 12),
                              Expanded(child: Text(t('serv.topeMes'), style: sans(15))),
                              _paso(t('serv.menos'), () {
                                setState(() {
                                  l.mes = (l.mes - 50).clamp(0, 5000).toDouble();
                                  _cambiado = true;
                                });
                              }, Icons.remove),
                              SizedBox(
                                width: 92,
                                child: Text(l.mes == 0 ? t('serv.sinTope') : _euros(l.mes),
                                    textAlign: TextAlign.center, style: sans(13, color: AureColors.doradoClaro)),
                              ),
                              _paso(t('serv.mas'), () {
                                setState(() {
                                  l.mes = (l.mes + 50).clamp(0, 5000).toDouble();
                                  _cambiado = true;
                                });
                              }, Icons.add),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(t('serv.prohibidas'), style: sans(14, color: AureColors.gris)),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final c in Limites.sensibles)
                              Pressable(
                                label: t('serv.sens.$c'),
                                onTap: () {
                                  Tacto.toque();
                                  setState(() {
                                    l.prohibidas.contains(c) ? l.prohibidas.remove(c) : l.prohibidas.add(c);
                                    _cambiado = true;
                                  });
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(20),
                                    color: l.prohibidas.contains(c) ? AureColors.dorado.withValues(alpha: 0.14) : null,
                                    border: Border.all(color: l.prohibidas.contains(c) ? AureColors.dorado : AureColors.linea),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(l.prohibidas.contains(c) ? Icons.block : Icons.check, size: 15,
                                          color: l.prohibidas.contains(c) ? AureColors.dorado : AureColors.gris),
                                      const SizedBox(width: 6),
                                      Text(t('serv.sens.$c'), style: sans(14)),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],

                      // Servicios conectados (los dice Haspeer; si aún no ha contestado, la lista general)
                      _titulo(t('serv.conectados')),
                      if (st.servicios != null && st.servicios!.isNotEmpty)
                        for (final e in st.servicios!.entries)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                            decoration: aureCard(active: e.value == 'conectado', radius: 16),
                            child: Row(
                              children: [
                                Icon(e.value == 'conectado' ? Icons.check_circle_outline : Icons.link_off,
                                    color: e.value == 'conectado' ? AureColors.dorado : AureColors.gris, size: 20),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(e.key, style: sans(15)),
                                      Text(t('serv.est.${e.value}') == 'serv.est.${e.value}' ? e.value : t('serv.est.${e.value}'),
                                          style: sans(12, color: AureColors.grisOscuro)),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Tacto.toque();
                                    e.value == 'conectado' ? st.desconectarServicio(e.key) : st.pedirConexion(e.key);
                                  },
                                  child: Text(e.value == 'conectado' ? t('serv.desconectar') : t('serv.conectar'),
                                      style: sans(14, color: AureColors.dorado)),
                                ),
                              ],
                            ),
                          )
                      else
                      for (final (icono, nombre, quienes) in [
                        (Icons.local_taxi_outlined, t('serv.cat.transporte'), 'Cabify · Uber · Bolt'),
                        (Icons.restaurant_outlined, t('serv.cat.comida'), 'Glovo · Just Eat · Uber Eats'),
                        (Icons.shopping_bag_outlined, t('serv.cat.compras'), 'Amazon'),
                      ])
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                          decoration: aureCard(radius: 16),
                          child: Row(
                            children: [
                              Icon(icono, color: AureColors.gris, size: 20),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(nombre, style: sans(15)),
                                    Text(quienes, style: sans(12, color: AureColors.grisOscuro)),
                                  ],
                                ),
                              ),
                              Text(t('serv.pronto'), style: sans(12, color: AureColors.gris)),
                            ],
                          ),
                        ),
                      const SizedBox(height: 8),
                      Text(t('serv.seguridad'), style: sans(12, color: AureColors.grisOscuro).copyWith(height: 1.5)),
                      const SizedBox(height: 20),
                      Center(
                        child: TextButton(
                          onPressed: () => Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => const HistorialPermisos())),
                          child: Text(t('serv.otrosPermisos'), style: sans(14, color: AureColors.dorado)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Guardar los límites
              if (_cambiado)
                Positioned(
                  left: 22,
                  right: 22,
                  bottom: 24,
                  child: SafeArea(
                    top: false,
                    child: Pressable(
                      label: t('serv.guardar'),
                      onTap: _guardando ? null : _guardar,
                      child: Container(
                        height: 54,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: AureColors.dorado, borderRadius: BorderRadius.circular(30)),
                        child: Text(t('serv.guardar'), style: sans(16, weight: FontWeight.w600, color: AureColors.negro)),
                      ),
                    ),
                  ),
                ),
              const PermisoOverlay(),
            ],
          );
        },
      ),
    );
  }

  @override
  void didUpdateWidget(covariant Servicios oldWidget) {
    super.didUpdateWidget(oldWidget);
    _gastos = PermisosStore.i.historialGastos();
  }
}
