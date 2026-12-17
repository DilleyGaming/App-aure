import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../conecta/catalogo.dart';
import '../conecta/catalogo_cache.dart';
import '../conecta/solicitudes.dart';
import '../ha/ha_home.dart';
import '../i18n.dart';
import '../permisos.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/hoja.dart';
import 'servicios.dart';

Future<void> abrirAureConecta(BuildContext context, HaHome home) {
  if (!home.esAdmin) return Future<void>.value();
  return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => AureConectaScreen(home: home)));
}

class AureConectaScreen extends StatefulWidget {
  const AureConectaScreen({super.key, required this.home});

  final HaHome home;

  @override
  State<AureConectaScreen> createState() => _AureConectaScreenState();
}

class _AureConectaScreenState extends State<AureConectaScreen> {
  final _buscar = TextEditingController();
  final _solicitudes = SolicitudesConectaStore();
  CategoriaConecta? _categoria;
  bool _sincronizando = false;
  bool _serviciosPedidos = false;
  final Set<String> _oauthEnCurso = {};
  DateTime? _ultimoIntento;

  @override
  void initState() {
    super.initState();
    _buscar.addListener(_actualizarBusqueda);
    widget.home.addListener(_casaCambio);
    _casaCambio();
  }

  @override
  void dispose() {
    widget.home.removeListener(_casaCambio);
    _buscar
      ..removeListener(_actualizarBusqueda)
      ..dispose();
    super.dispose();
  }

  void _casaCambio() {
    if (!widget.home.esAdmin || widget.home.status != HaStatus.connected)
      return;
    if (!_serviciosPedidos && widget.home.usuarioNombre != null) {
      _serviciosPedidos = true;
      PermisosStore.i.pedirServicios();
    }
    final ahora = DateTime.now();
    if (_ultimoIntento == null ||
        ahora.difference(_ultimoIntento!) > const Duration(seconds: 30)) {
      _ultimoIntento = ahora;
      unawaited(_sincronizarPendientes());
    }
  }

  Future<void> _sincronizarPendientes() async {
    if (_sincronizando ||
        !widget.home.esAdmin ||
        widget.home.status != HaStatus.connected) return;
    _sincronizando = true;
    try {
      await _solicitudes.sincronizar(widget.home);
    } finally {
      _sincronizando = false;
    }
  }

  void _actualizarBusqueda() => setState(() {});

  Map<String, String> get _servicios {
    final resultado = <String, String>{};
    for (final entrada
        in (PermisosStore.i.servicios ?? const <String, String>{}).entries) {
      resultado[normalizarBusqueda(entrada.key)] = entrada.value;
    }
    return resultado;
  }

  List<ConectorAure> get _catalogoVisible {
    final porId = <String, ConectorAure>{
      for (final conector in catalogoAure) conector.id: conector
    };
    // Solo se incorporan objetos producidos por el validador cerrado. El
    // catálogo compilado permanece si no hay respuesta válida.
    for (final conector in PermisosStore.i.catalogoConecta?.conectores ??
        const <ConectorAure>[]) {
      porId[conector.id] = conector;
    }
    return porId.values.toList(growable: false);
  }

  String? _servicioSoportado(ConectorAure conector) => switch (conector.id) {
        'spotify' => 'Spotify',
        _ => null,
      };

  String? _estadoServicio(ConectorAure conector) {
    if (PermisosStore.i.catalogoConecta?.origen !=
        OrigenCatalogoConecta.servidor) return null;
    final servicio = _servicioSoportado(conector) ?? conector.servicio;
    if (servicio == null) return null;
    return _servicios[normalizarBusqueda(servicio)];
  }

  bool _estaConectado(ConectorAure conector) {
    if (widget.home.status != HaStatus.connected) return false;
    if (conector.id == 'home-assistant') return true;
    return _estadoServicio(conector) == 'conectado';
  }

  bool _loOfreceLaCasa(ConectorAure conector) =>
      widget.home.status == HaStatus.connected &&
      _estadoServicio(conector) != null;

  String _estadoVisible(ConectorAure conector) {
    if (conector.id == 'home-assistant' &&
        widget.home.status != HaStatus.connected) {
      return t('conecta.estado.sinConexion');
    }
    if (_estaConectado(conector)) return t('conecta.estado.conectado');
    if (conector.id == 'spotify' &&
        widget.home.status == HaStatus.connected &&
        _estadoServicio(conector) == null) {
      return t('conecta.estado.comprobando');
    }
    if (_loOfreceLaCasa(conector)) {
      return _estadoServicio(conector) == 'desconectado'
          ? t('conecta.estado.noConectado')
          : t('conecta.estado.disponible');
    }
    return switch (conector.etapa) {
      EtapaConector.disponible => t('conecta.estado.disponible'),
      EtapaConector.beta => t('conecta.estado.proximamente'),
      EtapaConector.proximamente => t('conecta.estado.proximamente'),
    };
  }

  Color _colorEstado(ConectorAure conector) {
    if (_estaConectado(conector)) return AureColors.doradoClaro;
    if (_loOfreceLaCasa(conector) || conector.etapa == EtapaConector.disponible)
      return AureColors.dorado;
    return AureColors.gris;
  }

  IconData _iconoCategoria(CategoriaConecta categoria) => switch (categoria) {
        CategoriaConecta.hogar => Icons.home_outlined,
        CategoriaConecta.musica => Icons.graphic_eq,
        CategoriaConecta.entretenimiento => Icons.tv_outlined,
        CategoriaConecta.movilidad => Icons.directions_car_outlined,
        CategoriaConecta.compras => Icons.shopping_bag_outlined,
        CategoriaConecta.bienestar => Icons.favorite_border,
        CategoriaConecta.productividad => Icons.calendar_today_outlined,
        CategoriaConecta.otros => Icons.add_circle_outline,
      };

  IconData _iconoConector(ConectorAure conector) {
    if (conector.id == 'home-assistant') return Icons.hub_outlined;
    if (conector.id == 'matter') return Icons.qr_code_2;
    if (conector.id == 'spotify' ||
        conector.id == 'apple-music' ||
        conector.id == 'sonos') {
      return Icons.music_note;
    }
    if (conector.id == 'netflix') return Icons.play_circle_outline;
    if (conector.id == 'roborock') return Icons.cleaning_services_outlined;
    return _iconoCategoria(conector.categoria);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AureColors.negro,
      appBar: AppBar(
        backgroundColor: AureColors.negro,
        surfaceTintColor: Colors.transparent,
        title: Text(t('conecta.titulo'), style: serif(25)),
        actions: [
          if (widget.home.esAdmin)
            IconButton(
              tooltip: t('conecta.actividad'),
              onPressed: () => abrirServicios(context, widget.home),
              icon: Icon(Icons.receipt_long_outlined, color: AureColors.dorado),
            ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([widget.home, PermisosStore.i]),
        builder: (context, _) {
          final consulta = _buscar.text;
          final resultados = buscarConectores(
            consulta,
            catalogo: _catalogoVisible,
            categoria: _categoria,
          );
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: CustomScrollView(
                slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 10),
                  sliver: SliverList.list(
                    children: [
                      _cabecera(),
                      if (_mostrarEstadoCatalogo) ...[
                        const SizedBox(height: 12),
                        _estadoCatalogo(),
                      ],
                      const SizedBox(height: 22),
                      _campoBusqueda(),
                      const SizedBox(height: 16),
                      _categorias(),
                      const SizedBox(height: 26),
                      if (consulta.trim().isEmpty && _categoria == null) ...[
                        _resumenCasa(),
                        const SizedBox(height: 28),
                      ],
                      _tituloSeccion(
                        consulta.trim().isNotEmpty
                            ? t('conecta.resultados', {'q': consulta.trim()})
                            : _categoria == null
                                ? t('conecta.explorar')
                                : t('conecta.cat.${_categoria!.name}'),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
                if (resultados.isEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    sliver: SliverToBoxAdapter(child: _sinResultados(consulta)),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    sliver: SliverList.separated(
                      itemCount: resultados.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) => _tarjetaConector(resultados[index]),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(22, 28, 22, 48),
                  sliver: SliverToBoxAdapter(child: _pie()),
                ),
              ],
            ),
            ),
          );
        },
      ),
    );
  }

  Widget _cabecera() => Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [
              AureColors.panelAlto,
              AureColors.dorado.withValues(alpha: 0.08)
            ],
          ),
          border: Border.all(color: AureColors.linea),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 54,
              height: 54,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AureColors.negro.withValues(alpha: 0.45),
                border:
                    Border.all(color: AureColors.dorado.withValues(alpha: 0.5)),
              ),
              child: aureLogo(size: 32),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t('conecta.hero'), style: serif(27)),
                  const SizedBox(height: 7),
                  Text(t('conecta.heroSub'),
                      style: sans(14, color: AureColors.gris)
                          .copyWith(height: 1.45)),
                ],
              ),
            ),
          ],
        ),
      );

  bool get _mostrarEstadoCatalogo =>
      widget.home.status != HaStatus.connected ||
      PermisosStore.i.catalogoConecta?.origen == OrigenCatalogoConecta.guardado;

  Widget _estadoCatalogo() {
    final catalogo = PermisosStore.i.catalogoConecta;
    final sinConexion = widget.home.status != HaStatus.connected;
    final fecha = catalogo?.guardadoEn.toLocal();
    final fechaTexto = fecha == null
        ? null
        : '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}/${fecha.year} '
            '${fecha.hour.toString().padLeft(2, '0')}:${fecha.minute.toString().padLeft(2, '0')}';
    final texto = catalogo == null
        ? 'Sin conexión · mostrando el catálogo incluido en la app'
        : '${sinConexion ? 'Sin conexión · ' : ''}Catálogo guardado${fechaTexto == null ? '' : ' · $fechaTexto'}';
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('estado_catalogo_conecta'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: aureCard(radius: 16),
        child: Row(
          children: [
            Icon(
              sinConexion
                  ? Icons.cloud_off_outlined
                  : Icons.inventory_2_outlined,
              color: AureColors.dorado,
              size: 19,
            ),
            const SizedBox(width: 9),
            Expanded(
                child: Text(texto, style: sans(12, color: AureColors.gris))),
          ],
        ),
      ),
    );
  }

  Widget _campoBusqueda() => TextField(
        controller: _buscar,
        textInputAction: TextInputAction.search,
        style: sans(16),
        decoration: InputDecoration(
          hintText: t('conecta.buscar'),
          hintStyle: sans(15, color: AureColors.gris),
          prefixIcon: Icon(Icons.search, color: AureColors.dorado),
          suffixIcon: _buscar.text.isEmpty
              ? null
              : IconButton(
                  tooltip: t('conecta.limpiar'),
                  onPressed: _buscar.clear,
                  icon: Icon(Icons.close, color: AureColors.gris),
                ),
          filled: true,
          fillColor: AureColors.panel,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide(color: AureColors.linea),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide(color: AureColors.dorado),
          ),
        ),
      );

  Widget _categorias() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _filtro(null, t('conecta.todos'), Icons.auto_awesome_outlined),
            for (final categoria in CategoriaConecta.values.where(
              (categoria) => _catalogoVisible
                  .any((conector) => conector.categoria == categoria),
            ))
              _filtro(categoria, t('conecta.cat.${categoria.name}'),
                  _iconoCategoria(categoria)),
          ],
        ),
      );

  Widget _filtro(CategoriaConecta? categoria, String texto, IconData icono) {
    final activo = _categoria == categoria;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        selected: activo,
        onSelected: (_) => setState(() => _categoria = categoria),
        avatar: Icon(icono,
            size: 17, color: activo ? AureColors.negro : AureColors.dorado),
        label: Text(texto,
            style:
                sans(13, color: activo ? AureColors.negro : AureColors.crema)),
        selectedColor: AureColors.dorado,
        backgroundColor: AureColors.panel,
        side: BorderSide(color: activo ? AureColors.dorado : AureColors.linea),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        showCheckmark: false,
      ),
    );
  }

  Widget _resumenCasa() {
    final conectada = widget.home.status == HaStatus.connected;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: aureCard(active: conectada, radius: 22),
      child: Row(
        children: [
          Icon(conectada ? Icons.check_circle_outline : Icons.cloud_off_outlined,
              color: conectada ? AureColors.dorado : AureColors.gris, size: 28),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(conectada ? t('conecta.casaLista') : t('conecta.casaSinConexion'),
                    style: sans(16, weight: FontWeight.w500)),
                const SizedBox(height: 3),
                Text(
                  t('conecta.casaResumen', {
                    'h': '${widget.home.areas.length}',
                    'd': '${widget.home.devices.length}',
                  }),
                  style: sans(13, color: AureColors.gris),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tituloSeccion(String texto) => Text(
        texto.toUpperCase(),
        style: sans(12,
            color: AureColors.dorado, weight: FontWeight.w600, spacing: 1.8),
      );

  Widget _tarjetaConector(ConectorAure conector) {
    final conectado = _estaConectado(conector);
    return Pressable(
      label: '${conector.nombre}, ${_estadoVisible(conector)}',
      onTap: () => _abrirDetalle(conector),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 15, 14, 15),
        decoration: aureCard(active: conectado, radius: 20),
        child: Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: conectado
                    ? AureColors.dorado.withValues(alpha: 0.12)
                    : AureColors.panelAlto,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(_iconoConector(conector),
                  color:
                      conectado ? AureColors.doradoClaro : AureColors.dorado),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(conector.nombre,
                      style: sans(16, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(t(conector.descripcionClave),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: sans(13, color: AureColors.gris)),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Icon(
                          conectado
                              ? Icons.check_circle
                              : Icons.circle_outlined,
                          size: 14,
                          color: _colorEstado(conector)),
                      const SizedBox(width: 5),
                      Flexible(
                          child: Text(_estadoVisible(conector),
                              style: sans(12, color: _colorEstado(conector)))),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, color: AureColors.gris),
          ],
        ),
      ),
    );
  }

  Widget _sinResultados(String consulta) => Container(
        padding: const EdgeInsets.all(22),
        decoration: aureCard(radius: 22),
        child: Column(
          children: [
            Icon(Icons.travel_explore, color: AureColors.dorado, size: 34),
            const SizedBox(height: 12),
            Text(t('conecta.noEncontrado', {'q': consulta.trim()}),
                textAlign: TextAlign.center, style: serif(21)),
            const SizedBox(height: 7),
            Text(t('conecta.noEncontradoSub'),
                textAlign: TextAlign.center,
                style: sans(13, color: AureColors.gris)),
            const SizedBox(height: 18),
            _botonPrincipal(
                t('conecta.solicitar'), () => _abrirSolicitud(consulta.trim())),
          ],
        ),
      );

  Widget _pie() => Container(
        padding: const EdgeInsets.all(19),
        decoration: aureCard(radius: 20),
        child: Row(
          children: [
            Icon(Icons.add_link, color: AureColors.dorado),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t('conecta.falta'),
                      style: sans(15, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(t('conecta.faltaSub'),
                      style: sans(12, color: AureColors.gris)),
                ],
              ),
            ),
            TextButton(
              onPressed: () => _abrirSolicitud(_buscar.text.trim()),
              child: Text(t('conecta.pedir'),
                  style: sans(13, color: AureColors.dorado)),
            ),
          ],
        ),
      );

  Widget _botonPrincipal(String texto, VoidCallback? onTap) => SizedBox(
        width: double.infinity,
        height: 54,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: AureColors.dorado,
            foregroundColor: AureColors.negro,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          ),
          child: Text(texto,
              style:
                  sans(15, color: AureColors.negro, weight: FontWeight.w700)),
        ),
      );

  Future<void> _abrirDetalle(ConectorAure conector) async {
    await abrirHoja<void>(context, builder: (hoja) {
      final conectado = _estaConectado(conector);
      final servicioSoportado = _servicioSoportado(conector);
      final estadoConfirmado = _estadoServicio(conector) != null;
      final puedeConectar = servicioSoportado != null &&
          estadoConfirmado &&
          widget.home.status == HaStatus.connected &&
          !conectado;
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: AsaHoja()),
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: AureColors.panelAlto,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: AureColors.linea),
                  ),
                  child: Icon(_iconoConector(conector),
                      color: AureColors.dorado, size: 31),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                  child: Text(conector.nombre,
                      style: serif(28), textAlign: TextAlign.center)),
              const SizedBox(height: 6),
              Center(
                  child: Text(_estadoVisible(conector),
                      style: sans(13, color: _colorEstado(conector)))),
              const SizedBox(height: 18),
              Text(t(conector.descripcionClave),
                  style:
                      sans(15, color: AureColors.gris).copyWith(height: 1.5)),
              if (conector.capacidadesClaves.isNotEmpty) ...[
                const SizedBox(height: 23),
                _tituloSeccion(t('conecta.podra')),
                const SizedBox(height: 10),
                for (final capacidad in conector.capacidadesClaves)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Icon(Icons.check, color: AureColors.dorado, size: 18),
                        const SizedBox(width: 10),
                        Expanded(child: Text(t(capacidad), style: sans(14))),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: aureCard(radius: 18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lock_outline,
                        color: AureColors.dorado, size: 20),
                    const SizedBox(width: 11),
                    Expanded(
                        child: Text(t('conecta.privacidad'),
                            style: sans(13, color: AureColors.gris)
                                .copyWith(height: 1.45))),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              if (conectado && servicioSoportado == null)
                _botonPrincipal(t('conecta.listado'), () => Navigator.pop(hoja))
              else if (conectado && servicioSoportado != null)
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(hoja);
                    _confirmarDesconexion(conector);
                  },
                  icon: const Icon(Icons.link_off),
                  label: Text(t('conecta.desconectar', {'s': conector.nombre})),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: AureColors.crema,
                    side: BorderSide(color: AureColors.linea),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(27)),
                  ),
                )
              else if (puedeConectar)
                _botonPrincipal(t('conecta.conectar', {'s': conector.nombre}),
                    () {
                  Navigator.pop(hoja);
                  unawaited(_conectarServicio(conector));
                })
              else if (servicioSoportado != null)
                _botonPrincipal(t('conecta.estado.comprobando'), null)
              else
                _botonPrincipal(t('conecta.solicitar'), () {
                  Navigator.pop(hoja);
                  _abrirSolicitud(conector.nombre);
                }),
            ],
          ),
        ),
      );
    });
  }

  Future<void> _conectarServicio(ConectorAure conector) async {
    final servicio = _servicioSoportado(conector);
    if (servicio == null || !_oauthEnCurso.add(servicio)) return;
    _mensaje(t('conecta.preparando', {'s': conector.nombre}));
    try {
      final conexion = await PermisosStore.i.pedirConexion(servicio);
      if (!mounted) return;
      final uri = conexion.uriSegura;
      if (uri == null) throw ConexionUrlInvalida(servicio);
      final abierto =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!abierto) _mensaje(t('conecta.errorAbrir', {'s': conector.nombre}));
    } on ConexionTiempoAgotado {
      _mensaje(t('conecta.errorTiempo', {'s': conector.nombre}));
    } on ConexionUrlInvalida {
      _mensaje(t('conecta.errorUrl', {'s': conector.nombre}));
    } on ConexionNoDisponible {
      _mensaje(t('conecta.errorNoDisponible'));
    } catch (_) {
      _mensaje(t('conecta.errorAbrir', {'s': conector.nombre}));
    } finally {
      _oauthEnCurso.remove(servicio);
    }
  }

  Future<void> _confirmarDesconexion(ConectorAure conector) async {
    final servicio = _servicioSoportado(conector);
    if (servicio == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AureColors.panelAlto,
        title: Text(t('conecta.desconectarPregunta', {'s': conector.nombre}),
            style: serif(22)),
        content: Text(t('conecta.desconectarSub'),
            style: sans(14, color: AureColors.gris)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(t('comun.cancelar'))),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('conecta.desconectarAccion'),
                style: sans(14, color: AureColors.dorado)),
          ),
        ],
      ),
    );
    if (ok == true) {
      PermisosStore.i.desconectarServicio(servicio);
      _mensaje(t('conecta.desconexionPedida', {'s': conector.nombre}));
    }
  }

  Future<void> _abrirSolicitud(String inicial) async {
    final nombre = TextEditingController(text: inicial);
    final uso = TextEditingController();
    var guardando = false;
    String? error;
    await abrirHoja<void>(context, builder: (hoja) => StatefulBuilder(
          builder: (context, setModalState) => SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Center(child: AsaHoja()),
                  const SizedBox(height: 8),
                  Text(t('conecta.solicitudTitulo'), style: serif(27)),
                  const SizedBox(height: 7),
                  Text(t('conecta.solicitudSub'), style: sans(14, color: AureColors.gris).copyWith(height: 1.45)),
                  const SizedBox(height: 20),
                  TextField(
                    controller: nombre,
                    maxLength: 100,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: _decoracionCampo(t('conecta.nombreServicio')),
                  ),
                  const SizedBox(height: 13),
                  TextField(
                    controller: uso,
                    maxLength: 1200,
                    minLines: 3,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: _decoracionCampo(t('conecta.uso'), ayuda: t('conecta.usoEjemplo')),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: Text(error!, style: sans(13, color: const Color(0xFFE8A87C))),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(t('conecta.datos'), style: sans(12, color: AureColors.gris).copyWith(height: 1.4)),
                  const SizedBox(height: 20),
                  _botonPrincipal(
                    guardando ? t('conecta.guardando') : t('conecta.guardarSolicitud'),
                    guardando
                        ? null
                        : () async {
                            final servicio = nombre.text.trim();
                            if (servicio.isEmpty) {
                              setModalState(() => error = t('conecta.faltaNombre'));
                              return;
                            }
                            setModalState(() {
                              guardando = true;
                              error = null;
                            });
                            try {
                              final solicitud = await _solicitudes.guardar(nombre: servicio, uso: uso.text);
                              var entregada = false;
                              if (widget.home.esAdmin && widget.home.status == HaStatus.connected) {
                                await _solicitudes.sincronizar(widget.home);
                                final actuales = await _solicitudes.leer();
                                entregada = actuales.any((item) => item.id == solicitud.id && item.enviada);
                              }
                              if (!context.mounted) return;
                              Navigator.pop(hoja);
                              Tacto.confirmar();
                              _mensaje(t(entregada
                                  ? 'conecta.solicitudEnviada'
                                  : 'conecta.solicitudPendiente'));
                            } catch (_) {
                              if (context.mounted) {
                                setModalState(() {
                                  guardando = false;
                                  error = t('conecta.errorGuardar');
                                });
                              }
                            }
                          },
                  ),
                ],
              ),
            ),
          ),
        ));
    nombre.dispose();
    uso.dispose();
  }

  InputDecoration _decoracionCampo(String etiqueta, {String? ayuda}) =>
      InputDecoration(
        labelText: etiqueta,
        hintText: ayuda,
        alignLabelWithHint: true,
        labelStyle: sans(14, color: AureColors.gris),
        hintStyle: sans(13, color: AureColors.gris),
        filled: true,
        fillColor: AureColors.panel,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: AureColors.linea),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: AureColors.dorado),
        ),
      );

  void _mensaje(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          backgroundColor: AureColors.panelAlto,
          content: Text(texto, style: sans(14))),
    );
  }
}
