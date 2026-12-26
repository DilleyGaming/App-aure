import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../casa_viva/casa_viva_view.dart';
import '../casa_viva/luces_casa.dart';
import '../casa_viva/mandos.dart';
import '../casa_viva/modos.dart';
import '../casa_viva/plantas.dart';
import '../casa_viva/vivienda.dart';
import '../casas.dart';
import '../ha/ha_home.dart';
import '../i18n.dart';
import '../pantalla.dart';
import '../perfil.dart';
import '../theme.dart';
import '../uso.dart';
import '../widgets/device_tile.dart';
import '../utils.dart';
import '../widgets/common.dart';
import '../widgets/house_view.dart';
import '../widgets/presence_cycle.dart';
import '../widgets/reloj_seda.dart';
import 'casa_extra.dart';
import 'casas_vista.dart';
import 'rooms.dart';
import 'scenes.dart';

String saludoPersonal(HaHome home) {
  final nombre = PerfilStore.i.nombre(home);
  return nombre.isEmpty ? saludo() : '${saludo()}, $nombre';
}

/// Resumen del día: se actualiza solo con la casa y la agenda.
class TuDia extends StatefulWidget {
  const TuDia({super.key, required this.home, this.compacto = false});

  final HaHome home;
  final bool compacto;

  @override
  State<TuDia> createState() => _TuDiaState();
}

class _TuDiaState extends State<TuDia> {
  List<Evento> _eventos = [];
  Timer? _refresco;

  @override
  void initState() {
    super.initState();
    _cargar();
    _refresco = Timer.periodic(const Duration(minutes: 10), (_) => _cargar());
  }

  @override
  void dispose() {
    _refresco?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    final eventos = await widget.home.eventosHoy();
    if (mounted) setState(() => _eventos = eventos);
  }

  @override
  Widget build(BuildContext context) {
    final texto = widget.home.status == HaStatus.connected
        ? resumenDia(widget.home, _eventos)
        : resumenCasa(widget.home);
    if (widget.compacto) {
      return Text(texto, style: sans(15, color: AureColors.gris), maxLines: 3, overflow: TextOverflow.ellipsis);
    }
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: aureCard(radius: 22),
      child: Column(
        children: [
          Text(t('inicio.tuDia'), style: sans(14, color: AureColors.dorado)),
          const SizedBox(height: 6),
          Text(texto, textAlign: TextAlign.center, style: serif(18, height: 1.45)),
        ],
      ),
    );
  }
}

/// Pestaña de inicio en el móvil.
class HomeTab extends StatelessWidget {
  const HomeTab({super.key, required this.home, required this.alVerHabitaciones, this.alPerfil});

  final HaHome home;
  final VoidCallback alVerHabitaciones;
  final VoidCallback? alPerfil;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([home, PerfilStore.i]),
      builder: (context, _) {
        final viva = Viviendas.i.para(home);
        if (viva != null) return _InicioVivo(home: home, vivienda: viva, alPerfil: alPerfil ?? () {}, resto: _resto(context, viva: true, grande: viva.grande));
        final casa = estadoCasa(home);
        return SafeArea(
          bottom: false,
          child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 46, 22, 40),
          children: [
            if (!PerfilStore.i.invitado) ...[
              const SelectorCasa(),
              if (CasasStore.i.casas.length > 1) const SizedBox(height: 14),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: Text(saludoPersonal(home), style: serif(30))),
                aureLogo(size: 38),
              ],
            ),
            const SizedBox(height: 22),
            TuDia(home: home),
            if (home.personasEstado.isNotEmpty && !PerfilStore.i.invitado) ...[
              const SizedBox(height: 18),
              QuienEnCasa(home: home),
            ],
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.fromLTRB(8, 18, 8, 10),
              decoration: aureCard(radius: 26),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: HouseView(niveles: casa.niveles, colores: casa.colores),
              ),
            ),
            const SizedBox(height: 18),
            ..._resto(context),
          ],
        ),
        );
      },
    );
  }

  /// Todo lo demás del inicio: datos, accesos, lo que sueles usar, escenas y habitaciones.
  List<Widget> _resto(BuildContext context, {bool viva = false, bool grande = false}) => [
            if (!grande) Row(
              children: [
                Expanded(child: _Dato(Icons.lightbulb_outline, '${home.lightsOn}', t('inicio.luces'))),
                const SizedBox(width: 10),
                Expanded(
                  child: _Dato(
                    Icons.thermostat,
                    home.insideTemp == null ? '—' : '${grados(home.insideTemp!)}°',
                    t('inicio.dentro'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: _Dato(Icons.music_note_outlined, '${home.playing}', t('inicio.sonando'))),
              ],
            ),
            if (!grande) const SizedBox(height: 10),
            AccesosCasa(home: home),
            // Lo que sueles usar a esta hora, arriba y a mano.
            if (!PerfilStore.i.invitado) ...[
              for (final (i, id) in Uso.i
                  .paraAhora()
                  .where((id) => home.devices.any((d) => d.id == id))
                  .indexed) ...[
                if (i == 0) ...[
                  const SizedBox(height: 26),
                  Text(t('inicio.paraTi'), style: serif(22)),
                  const SizedBox(height: 12),
                ],
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: DeviceTile(key: ValueKey('parati-$id'), entity: home.entities[id]!, home: home),
                ),
              ],
            ],
            // En una villa, las escenas ya están arriba y las habitaciones, en su plano.
            if (!grande) ...[
            const SizedBox(height: 26),
            Text(t('nav.escenas'), style: serif(22), textAlign: viva ? TextAlign.center : null),
            const SizedBox(height: 12),
            if (viva)
              EscenasEnPareja(home: home)
            else
    SizedBox(
              height: 132,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: escenasAure.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, i) => SceneCard(escena: escenasAure[i], home: home, compacta: true),
              ),
            ),
            const SizedBox(height: 26),
            if (viva)
              Text(t('nav.habitaciones'), style: serif(22), textAlign: TextAlign.center)
            else
            Row(
              children: [
                Expanded(child: Text(t('nav.habitaciones'), style: serif(22))),
                TextButton(
                  onPressed: alVerHabitaciones,
                  child: Text(t('inicio.verTodas'), style: sans(14, color: AureColors.dorado)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            RoomsGrid(home: home, limite: 4),
            if (viva)
              Center(
                child: TextButton(
                  onPressed: alVerHabitaciones,
                  child: Text(t('inicio.verTodas'), style: sans(15, color: AureColors.dorado)),
                ),
              ),
            ],
      ];
}

/// Inicio con las habitaciones de la casa: la imagen arriba, sus mandos y, debajo, todo lo demás.
class _InicioVivo extends StatelessWidget {
  const _InicioVivo({required this.home, required this.vivienda, required this.alPerfil, required this.resto});

  final HaHome home;
  final Vivienda vivienda;
  final VoidCallback alPerfil;
  final List<Widget> resto;

  @override
  Widget build(BuildContext context) {
    final estancias = vivienda.visibles(home);
    final arriba = MediaQuery.paddingOf(context).top;
    return LayoutBuilder(
      builder: (context, c) {
        final alto = math.min(math.max(c.maxHeight * (vivienda.grande ? .46 : .53), vivienda.grande ? 300.0 : 330.0), c.maxWidth * 1.3);
        return ValueListenableBuilder<String?>(
          valueListenable: estanciaVista,
          builder: (context, vista, _) {
            final e = estancias.firstWhere((x) => x.id == vista, orElse: () => estancias.first);
            return ListView(
              padding: const EdgeInsets.only(bottom: 40),
              children: [
                SizedBox(
                  height: alto,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PasaEstancias(home: home, estancias: estancias),
                      const IgnorePointer(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: SizedBox(
                            height: 130,
                            width: double.infinity,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0xA60A0A0C), Color(0x000A0A0C)],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: arriba + 8,
                        left: 18,
                        right: 18,
                        child: CabeceraViva(home: home, alPerfil: alPerfil),
                      ),
                      Positioned(
                        left: 24,
                        right: 24,
                        bottom: 14,
                        child: IgnorePointer(child: TituloEstancia(home: home, estancia: e)),
                      ),
                    ],
                  ),
                ),
                // En una villa, un solo botón para ir a cualquier sitio; en un piso, las miniaturas van debajo.
                if (vivienda.grande)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 22),
                    child: BotonCasa(home: home, vivienda: vivienda, estancia: e),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: MandosEstancia(key: ValueKey(e.id), home: home, vivienda: vivienda, estancia: e),
                  ),
                ),
                if (!vivienda.grande) ...[
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Miniaturas(home: home, estancias: estancias),
                  ),
                ],
                TodoEstancia(home: home, vivienda: vivienda, estancia: e),
                if (vivienda.grande) ...[
                  const SizedBox(height: 6),
                  Text(t('nav.escenas'), textAlign: TextAlign.center, style: serif(22)),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 46,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: escenasDe(home).length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, i) => ScenePill(escena: escenasDe(home)[i], home: home),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!vivienda.grande && lucesDeCasa(home).length > 1) ...[TarjetaLucesCasa(home: home), const SizedBox(height: 22)],
                      if (!PerfilStore.i.invitado && CasasStore.i.casas.length > 1) ...[
                        const SelectorCasa(),
                        const SizedBox(height: 14),
                      ],
                      TuDia(home: home),
                      if (home.personasEstado.isNotEmpty && !PerfilStore.i.invitado) ...[
                        const SizedBox(height: 18),
                        QuienEnCasa(home: home),
                      ],
                      const SizedBox(height: 18),
                      ...resto,
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato(this.icono, this.valor, this.texto);

  final IconData icono;
  final String valor;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: aureCard(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(icono, size: 20, color: AureColors.dorado),
          const SizedBox(height: 8),
          Text(valor, textAlign: TextAlign.center, style: serif(24)),
          FittedBox(fit: BoxFit.scaleDown, child: Text(texto, style: sans(13, color: AureColors.gris), maxLines: 1)),
        ],
      ),
    );
  }
}

/// Panel izquierdo en tablet: reloj, saludo, tu día, la casa y escenas rápidas.
class HousePanel extends StatelessWidget {
  const HousePanel({super.key, required this.home, required this.alAjustes});

  final HaHome home;
  final VoidCallback alAjustes;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([home, PerfilStore.i]),
      builder: (context, _) {
        final viva = Viviendas.i.para(home);
        if (viva != null) return PanelCasaViva(home: home, vivienda: viva, alAjustes: alAjustes);
        final casa = estadoCasa(home);
        return LayoutBuilder(
          builder: (context, c) {
            final bajo = c.maxHeight < 680;
            return Padding(
              padding: EdgeInsets.fromLTRB(32, bajo ? 16 : 24, 32, bajo ? 16 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      aureLogo(size: 30),
                      const SizedBox(width: 12),
                      Text('AURÉ', style: sans(17, spacing: 8, weight: FontWeight.w300)),
                      const Spacer(),
                      IconButton(
                        tooltip: t('nav.ajustes'),
                        onPressed: alAjustes,
                        icon: const Icon(Icons.tune, color: AureColors.gris),
                      ),
                    ],
                  ),
                  SizedBox(height: bajo ? 8 : 20),
                  Reloj(style: serif(bajo ? 54 : 72, height: 1)),
                  const SizedBox(height: 8),
                  Text('${saludoPersonal(home)}.', style: serif(bajo ? 22 : 26, color: AureColors.doradoClaro)),
                  const SizedBox(height: 6),
                  TuDia(home: home, compacto: true),
                  SizedBox(height: bajo ? 10 : 18),
                  // La casa se encoge si no hay sitio.
                  Expanded(
                    child: Center(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: HouseView(niveles: casa.niveles, colores: casa.colores),
                      ),
                    ),
                  ),
                  SizedBox(height: bajo ? 10 : 18),
                  SizedBox(
                    height: 46,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: escenasDe(home).length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, i) => ScenePill(escena: escenasDe(home)[i], home: home),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Pantalla de reposo para las tablets de pared: la casa "a la espera".
class AmbientScreen extends StatelessWidget {
  const AmbientScreen({super.key, required this.home, required this.alDespertar});

  final HaHome home;
  final VoidCallback alDespertar;

  @override
  Widget build(BuildContext context) {
    final atenuar = PantallaStore.i.atenuarAhora();
    final contenido = PantallaStore.i.relojSeda ? _seda(context) : Material(
      color: AureColors.negro,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: alDespertar,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
            child: Column(
              children: [
                // El reloj ocupa el sitio que queda, sin pisar nunca los textos de abajo.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, c) {
                      final porAlto = c.maxHeight / 1.16;
                      final tamano = math.min(math.min(c.maxWidth * 0.8, porAlto), 440.0);
                      return Center(child: PresenceCycle(tamano: math.max(tamano, 120.0), home: home));
                    },
                  ),
                ),
                const SizedBox(height: 14),
                ListenableBuilder(
                  listenable: home,
                  builder: (context, _) => Column(
                    children: [
                      Text(resumenCasa(home), textAlign: TextAlign.center, style: sans(14, color: AureColors.gris)),
                      const SizedBox(height: 6),
                      Text(
                        home.palabraActual == null ? t('reposo.toca') : t('reposo.pista', {'p': home.palabraActual!}),
                        textAlign: TextAlign.center,
                        style: sans(13, color: AureColors.grisOscuro, spacing: 0.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!atenuar) return contenido;
    // Modo noche activado en Ajustes: misma pantalla, solo más tenue.
    return ColoredBox(
      color: Colors.black,
      child: Opacity(opacity: PantallaStore.i.brilloNoche, child: contenido),
    );
  }

  /// El reloj de seda a pantalla completa, con el estado de la casa muy discreto debajo.
  Widget _seda(BuildContext context) => Material(
        color: const Color(0xFF09080A),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: alDespertar,
          child: RelojSeda(
            pie: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 26),
                child: ListenableBuilder(
                  listenable: home,
                  builder: (context, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(fechaLarga(DateTime.now()), textAlign: TextAlign.center, style: sans(17, color: const Color(0xFFD9CFBE))),
                      const SizedBox(height: 6),
                      Text(resumenCasa(home), textAlign: TextAlign.center, style: sans(14, color: AureColors.gris)),
                      const SizedBox(height: 6),
                      Text(
                        home.palabraActual == null ? t('reposo.toca') : t('reposo.pista', {'p': home.palabraActual!}),
                        textAlign: TextAlign.center,
                        style: sans(13, color: AureColors.grisOscuro),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
