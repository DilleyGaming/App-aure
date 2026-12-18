import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../ha/ha_home.dart';
import '../i18n.dart';
import '../screens/escanear.dart';
import '../screens/instalador.dart' show InstaladorScreen;
import '../theme.dart';
import 'box_qr_parser.dart';
import 'install_api_client.dart';
import 'install_session_store.dart';
import 'installer_controller.dart';
import 'installer_models.dart';

class InstallerLanding extends StatefulWidget {
  const InstallerLanding({super.key, required this.home});
  final HaHome home;
  @override
  State<InstallerLanding> createState() => _InstallerLandingState();
}

class _InstallerLandingState extends State<InstallerLanding> {
  late final InstallerController controller;
  late final InstallSessionStore store;
  bool loaded = false;
  String installerToken = '';
  @override
  void initState() {
    super.initState();
    store = const SecureInstallSessionStore();
    controller = InstallerController(
      store: store,
      gateway: InstallApiClient(
          baseUrl: () => widget.home.baseUrl,
          accessToken: () => installerToken,
          fingerprint:
              '0000000000000000000000000000000000000000000000000000000000000000'),
    );
    _loadSession();
  }

  Future<void> _loadSession() async {
    try {
      final local = await store.read();
      final connection = await store.readConnection();
      final token = await store.readToken();
      if (local == null ||
          connection == null ||
          token == null ||
          token.isEmpty) {
        if (local != null || token != null) await store.clear();
        return;
      }
      installerToken = token;
      controller.gateway = InstallApiClient(
        baseUrl: () => connection.baseUrl,
        accessToken: () => installerToken,
        fingerprint: connection.fingerprint,
      );
      await controller.resume();
    } finally {
      if (mounted) setState(() => loaded = true);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void openWizard() => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) =>
          InstallerWizard(home: widget.home, controller: controller)));
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('inst.titulo'))),
        body: !loaded
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(20), children: [
                Text(t('install.welcome'), style: serif(28)),
                const SizedBox(height: 8),
                Text(t('install.welcomeSub'),
                    style: sans(14, color: AureColors.gris)),
                const SizedBox(height: 24),
                _option(Icons.add_home_work_outlined, t('install.new'),
                    t('install.newSub'), () {
                  controller.session = null;
                  openWizard();
                }),
                _option(
                    Icons.restore,
                    t('install.continue'),
                    t('install.continueSub'),
                    controller.canResume ? openWizard : null,
                    key: const ValueKey('continue-installation')),
                _option(
                    Icons.fact_check_outlined,
                    t('install.checkHome'),
                    t('install.checkHomeSub'),
                    () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => InstaladorScreen(home: widget.home)))),
              ]),
      );
  Widget _option(
          IconData icon, String title, String subtitle, VoidCallback? tap,
          {Key? key}) =>
      Card(
          key: key,
          child: ListTile(
              enabled: tap != null,
              leading: Icon(icon, color: AureColors.dorado),
              title: Text(title),
              subtitle: Text(subtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: tap));
}

Future<bool> _confirmOperation(
    BuildContext context, PreparedInstallOperation operation) async {
  return await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
                title: Text(operation.summary),
                content: Text(operation.message),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(t('comun.cancelar'))),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(t('install.confirm'))),
                ],
              )) ==
      true;
}

class InstallerWizard extends StatelessWidget {
  const InstallerWizard(
      {super.key, required this.home, required this.controller});
  final HaHome home;
  final InstallerController controller;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final step = controller.session?.step ?? InstallStep.connect;
        return Scaffold(
          appBar: AppBar(
              title: Text(t('install.step', {
            'n': '${InstallStep.values.indexOf(step) + 1}',
            'total': '${InstallStep.values.length}'
          }))),
          body: Stack(children: [
            Positioned.fill(child: _screen(step)),
            if (controller.busy)
              const Positioned.fill(
                  child: ColoredBox(
                      color: Color(0x66000000),
                      child: Center(child: CircularProgressIndicator()))),
          ]),
        );
      });
  Widget _screen(InstallStep step) => switch (step) {
        InstallStep.connect => _ConnectStep(controller: controller),
        InstallStep.home => _HomeStep(controller: controller),
        InstallStep.rooms => _RoomsStep(home: home, controller: controller),
        InstallStep.devices => _DevicesStep(home: home, controller: controller),
        InstallStep.voice => _VoiceStep(home: home, controller: controller),
        InstallStep.check => _CheckStep(controller: controller),
        InstallStep.handover => _HandoverStep(controller: controller),
      };
}

class _StepFrame extends StatelessWidget {
  const _StepFrame(
      {required this.title,
      required this.child,
      this.onBack,
      this.onSkip,
      this.onNext,
      this.nextLabel});
  final String title;
  final Widget child;
  final VoidCallback? onBack, onSkip, onNext;
  final String? nextLabel;
  @override
  Widget build(BuildContext context) => SafeArea(
          child: Column(children: [
        Expanded(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          Text(title, style: serif(26)),
          const SizedBox(height: 18),
          child
        ])),
        Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              if (onBack != null)
                TextButton(onPressed: onBack, child: Text(t('install.back'))),
              if (onSkip != null)
                TextButton(onPressed: onSkip, child: Text(t('install.skip'))),
              const Spacer(),
              FilledButton(
                  onPressed: onNext,
                  child: Text(nextLabel ?? t('install.next'))),
            ])),
      ]));
}

class _ConnectStep extends StatefulWidget {
  const _ConnectStep({required this.controller});
  final InstallerController controller;
  @override
  State<_ConnectStep> createState() => _ConnectStepState();
}

class _ConnectStepState extends State<_ConnectStep> {
  BoxQrPayload? payload;
  String? error;
  final identity = TextEditingController();
  final pin = TextEditingController();
  @override
  void dispose() {
    identity.dispose();
    pin.dispose();
    super.dispose();
  }

  Future<void> scan() async {
    final raw = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const EscanearScreen()));
    if (raw == null) return;
    try {
      setState(() {
        payload = parseBoxQr(raw);
        error = null;
      });
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => _StepFrame(
        title: t('install.p1'),
        onSkip: () => widget.controller.skip(InstallStep.connect,
            (operation) => _confirmOperation(context, operation)),
        onNext: payload == null ||
                identity.text.trim().isEmpty ||
                pin.text.isEmpty
            ? null
            : () async {
                var sessionToken = '';
                final client = InstallApiClient(
                    baseUrl: () => payload!.baseUrl.toString(),
                    accessToken: () => sessionToken,
                    fingerprint: payload!.fingerprint);
                sessionToken = await client.bootstrap(
                    boxId: payload!.boxId,
                    claimCode: payload!.claimCode,
                    identity: identity.text.trim(),
                    pin: pin.text);
                widget.controller.gateway = client;
                await widget.controller.start(
                    id: payload!.boxId,
                    baseUrl: payload!.baseUrl,
                    fingerprint: payload!.fingerprint,
                    token: sessionToken);
                pin.clear();
                if (!mounted) return;
                if (widget.controller.session?.diagnostics.requiredOk != true) {
                  setState(() => error =
                      'Corrige los diagnósticos obligatorios indicados por la caja.');
                  return;
                }
                payload = null; // Claim code is intentionally discarded.
                await widget.controller.complete(InstallStep.connect,
                    (operation) => _confirmOperation(context, operation));
              },
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t('install.p1Help')),
          const SizedBox(height: 16),
          OutlinedButton.icon(
              key: const ValueKey('scan-box-qr'),
              onPressed: scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(t('install.scanBox'))),
          if (payload != null)
            ListTile(
                leading: Icon(Icons.verified, color: AureColors.dorado),
                title: Text(payload!.boxId),
                subtitle: Text(payload!.baseUrl.toString())),
          if (error != null)
            Text(error!, style: const TextStyle(color: Colors.redAccent)),
          TextField(
              controller: identity,
              autocorrect: false,
              decoration:
                  const InputDecoration(labelText: 'Identidad del instalador'),
              onChanged: (_) => setState(() {})),
          TextField(
              controller: pin,
              obscureText: true,
              enableSuggestions: false,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'PIN del instalador'),
              onChanged: (_) => setState(() {})),
          const SizedBox(height: 12),
          Text(t('install.p1Checks'), style: sans(13, color: AureColors.gris)),
          if (widget.controller.session != null) ...[
            _diagnostic(
                'Plantilla',
                widget.controller.session!.diagnostics.templateOk,
                widget.controller.session!.diagnostics.templateVersion),
            _diagnostic('Internet',
                widget.controller.session!.diagnostics.internetOk, ''),
            _diagnostic(
                'Reloj', widget.controller.session!.diagnostics.clockOk, ''),
            _diagnostic(
                'Zona horaria',
                widget.controller.session!.diagnostics.timezoneOk,
                widget.controller.session!.diagnostics.timezone),
          ],
        ]),
      );

  Widget _diagnostic(String label, bool ok, String detail) => ListTile(
      dense: true,
      leading: Icon(ok ? Icons.check_circle : Icons.error_outline,
          color: ok ? Colors.green : Colors.redAccent),
      title: Text(label),
      subtitle: detail.isEmpty ? null : Text(detail));
}

class _HomeStep extends StatefulWidget {
  const _HomeStep({required this.controller});
  final InstallerController controller;
  @override
  State<_HomeStep> createState() => _HomeStepState();
}

class _HomeStepState extends State<_HomeStep> {
  final name = TextEditingController();
  final location = TextEditingController();
  String country = 'ES';
  String language = 'es';
  HomeKind kind = HomeKind.apartment;
  @override
  void initState() {
    super.initState();
    final s = widget.controller.session;
    name.text = s?.homeName ?? '';
    location.text = s?.location ?? '';
    country = s?.country ?? 'ES';
    language = s?.language ?? 'es';
    kind = s?.kind ?? HomeKind.apartment;
  }

  @override
  void dispose() {
    name.dispose();
    location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _StepFrame(
      title: t('install.p2'),
      onBack: () => widget.controller.goTo(InstallStep.connect,
          (operation) => _confirmOperation(context, operation)),
      onSkip: () => widget.controller.skip(InstallStep.home,
          (operation) => _confirmOperation(context, operation)),
      onNext: name.text.trim().isEmpty
          ? null
          : () => widget.controller.setHome(
              name: name.text,
              country: country,
              language: language,
              kind: kind,
              location: location.text,
              confirm: (operation) => _confirmOperation(context, operation)),
      child: Column(children: [
        TextField(
            controller: name,
            decoration: InputDecoration(labelText: t('install.homeName')),
            onChanged: (_) => setState(() {})),
        DropdownButtonFormField(
            value: country,
            decoration: InputDecoration(labelText: t('install.country')),
            items: const [
              DropdownMenuItem(value: 'ES', child: Text('España')),
              DropdownMenuItem(
                  value: 'AE', child: Text('Emiratos Árabes Unidos'))
            ],
            onChanged: (v) => setState(() => country = v!)),
        TextField(
            controller: location,
            decoration: InputDecoration(labelText: t('install.location'))),
        DropdownButtonFormField(
            value: language,
            decoration: InputDecoration(labelText: t('install.language')),
            items: const [
              DropdownMenuItem(value: 'es', child: Text('Español')),
              DropdownMenuItem(value: 'en', child: Text('English')),
              DropdownMenuItem(value: 'ar', child: Text('العربية'))
            ],
            onChanged: (v) => setState(() => language = v!)),
        DropdownButtonFormField(
            value: kind,
            decoration: InputDecoration(labelText: t('install.homeKind')),
            items: HomeKind.values
                .map((e) => DropdownMenuItem(
                    value: e, child: Text(t('install.kind.${e.name}'))))
                .toList(),
            onChanged: (v) => setState(() => kind = v!)),
      ]));
}

class _RoomsStep extends StatefulWidget {
  const _RoomsStep({required this.home, required this.controller});
  final HaHome home;
  final InstallerController controller;
  @override
  State<_RoomsStep> createState() => _RoomsStepState();
}

class _RoomsStepState extends State<_RoomsStep> {
  late List<InstallRoom> rooms;
  @override
  void initState() {
    super.initState();
    rooms = widget.controller.session!.rooms.isNotEmpty
        ? [...widget.controller.session!.rooms]
        : _defaults(widget.controller.session!.kind);
  }

  List<InstallRoom> _defaults(HomeKind kind) => [
        'Salón',
        'Cocina',
        'Dormitorio',
        'Baño',
        if (kind != HomeKind.apartment) 'Exterior'
      ].map((n) => InstallRoom(name: n, aliases: _aliases(n))).toList();
  List<String> _aliases(String n) {
    final x = n.toLowerCase().replaceAll('ó', 'o').replaceAll('ñ', 'n');
    if (x == 'salon') return ['comedor', 'sala'];
    if (x == 'dormitorio') return ['habitacion', 'cuarto'];
    if (x == 'bano') return ['aseo'];
    return [x];
  }

  Future<void> add() async {
    final c = TextEditingController();
    final value = await showDialog<String>(
        context: context,
        builder: (_) => AlertDialog(
                title: Text(t('install.addRoom')),
                content: TextField(controller: c, autofocus: true),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(t('comun.cancelar'))),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, c.text.trim()),
                      child: Text(t('comun.guardar')))
                ]));
    if (value != null && value.isNotEmpty)
      setState(
          () => rooms.add(InstallRoom(name: value, aliases: _aliases(value))));
  }

  Future<void> edit(int index) async {
    final current = rooms[index];
    final name = TextEditingController(text: current.name);
    final aliases = TextEditingController(text: current.aliases.join(', '));
    final save = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
              title: const Text('Editar estancia'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Nombre')),
                TextField(
                    controller: aliases,
                    decoration: const InputDecoration(labelText: 'Alias')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(t('comun.cancelar'))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(t('comun.guardar'))),
              ],
            ));
    if (save == true && name.text.trim().isNotEmpty) {
      setState(() => rooms[index] = InstallRoom(
          id: current.id,
          name: normalizeInstallText(name.text),
          aliases: normalizeAliases(aliases.text.split(',')),
          applied: current.applied));
    }
    name.dispose();
    aliases.dispose();
  }

  Future<void> apply() async {
    final applied = rooms
        .map((room) => InstallRoom(
            id: room.id, name: room.name, aliases: room.aliases, applied: true))
        .toList();
    await widget.controller.setRooms(
        applied, (operation) => _confirmOperation(context, operation));
    if (!mounted) return;
    rooms = applied;
    await widget.controller.complete(InstallStep.rooms,
        (operation) => _confirmOperation(context, operation));
  }

  @override
  Widget build(BuildContext context) => _StepFrame(
      title: t('install.p3'),
      onBack: () => widget.controller.goTo(InstallStep.home,
          (operation) => _confirmOperation(context, operation)),
      onSkip: () => widget.controller.skip(InstallStep.rooms,
          (operation) => _confirmOperation(context, operation)),
      onNext: rooms.isEmpty ? null : apply,
      child: Column(children: [
        for (var i = 0; i < rooms.length; i++)
          ListTile(
              title: Text(rooms[i].name),
              subtitle: Text(rooms[i].aliases.join(' · ')),
              onTap: () => edit(i),
              leading: Icon(
                  rooms[i].applied ? Icons.check_circle : Icons.room_outlined),
              trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => rooms.removeAt(i)))),
        OutlinedButton.icon(
            onPressed: add,
            icon: const Icon(Icons.add),
            label: Text(t('install.addRoom')))
      ]));
}

class _DevicesStep extends StatefulWidget {
  const _DevicesStep({required this.home, required this.controller});
  final HaHome home;
  final InstallerController controller;
  @override
  State<_DevicesStep> createState() => _DevicesStepState();
}

class _DevicesStepState extends State<_DevicesStep> {
  Future<void> _configure(InstallDevice device) async {
    final name = TextEditingController(text: device.name);
    final aliases = TextEditingController(text: device.aliases.join(', '));
    var room = device.room;
    var kind = device.kind ?? 'other';
    final save = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, setDialog) => AlertDialog(
                  title: Text(device.id),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: name,
                        decoration: InputDecoration(
                            labelText: t('install.deviceName'))),
                    DropdownButtonFormField<String>(
                        initialValue: room,
                        decoration:
                            InputDecoration(labelText: t('install.room')),
                        items: widget.controller.session!.rooms
                            .map((r) => DropdownMenuItem(
                                value: r.name, child: Text(r.name)))
                            .toList(),
                        onChanged: (v) => setDialog(() => room = v)),
                    TextField(
                        controller: aliases,
                        decoration:
                            InputDecoration(labelText: t('install.aliases'))),
                    DropdownButtonFormField<String>(
                        initialValue: kind,
                        decoration: InputDecoration(
                            labelText: t('install.connectedThing')),
                        items: const [
                          'other',
                          'lamp',
                          'heater',
                          'pool_pump',
                          'charger'
                        ]
                            .map((v) => DropdownMenuItem(
                                value: v, child: Text(t('install.device.$v'))))
                            .toList(),
                        onChanged: (v) => setDialog(() => kind = v!)),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(t('comun.cancelar'))),
                    FilledButton(
                        onPressed: room == null || name.text.trim().isEmpty
                            ? null
                            : () => Navigator.pop(context, true),
                        child: Text(t('comun.guardar')))
                  ],
                )));
    if (save != true || room == null) return;
    final aliasList = aliases.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    await widget.controller.configureDevice(
        device.copyWith(
            name: name.text.trim(),
            room: room,
            aliases: aliasList,
            kind: kind,
            applied: true),
        (operation) => _confirmOperation(context, operation));
  }

  @override
  Widget build(BuildContext context) => _StepFrame(
      title: t('install.p4'),
      onBack: () => widget.controller.goTo(InstallStep.rooms,
          (operation) => _confirmOperation(context, operation)),
      onSkip: () => widget.controller.skip(InstallStep.devices,
          (operation) => _confirmOperation(context, operation)),
      onNext: widget.controller.devices.any((d) => !d.applied)
          ? null
          : () => widget.controller.complete(InstallStep.devices,
              (operation) => _confirmOperation(context, operation)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(
            spacing: 8,
            children: ['zigbee', 'matter', 'homekit', 'wifi']
                .map((p) => OutlinedButton(
                    onPressed: () => widget.controller.discover(p,
                        (operation) => _confirmOperation(context, operation)),
                    child: Text('${t('install.search')} $p')))
                .toList()),
        if (widget.controller.devices.isEmpty)
          Padding(
              padding: const EdgeInsets.all(24),
              child:
                  Text(t('install.noNewDevices'), textAlign: TextAlign.center)),
        for (final d in widget.controller.devices)
          Card(
              child: ListTile(
                  leading: Icon(
                      d.available ? Icons.sensors : Icons.portable_wifi_off),
                  title: Text(d.name.isEmpty ? d.id : d.name),
                  subtitle: Text(
                      '${d.protocol} · ${d.room ?? t('inst.sinEstancia')}'),
                  onTap: () => _configure(d),
                  trailing: IconButton(
                      icon: const Icon(Icons.visibility_outlined),
                      onPressed: () => widget.controller.identify(
                          d.id,
                          (operation) =>
                              _confirmOperation(context, operation))))),
        Text(t('install.heaterSafety'),
            style: sans(12, color: AureColors.gris)),
      ]));
}

class _VoiceStep extends StatelessWidget {
  const _VoiceStep({required this.home, required this.controller});
  final HaHome home;
  final InstallerController controller;
  @override
  Widget build(BuildContext context) {
    final microphones =
        controller.devices.where((d) => d.isMicrophone).toList();
    return _StepFrame(
        title: t('install.p10'),
        onBack: () => controller.goTo(InstallStep.devices,
            (operation) => _confirmOperation(context, operation)),
        onSkip: () => controller.skip(InstallStep.voice,
            (operation) => _confirmOperation(context, operation)),
        onNext: controller.microphonesAssigned
            ? () => controller.complete(InstallStep.voice,
                (operation) => _confirmOperation(context, operation))
            : null,
        child: Column(children: [
          if (microphones.isEmpty)
            const ListTile(
                leading: Icon(Icons.mic_off_outlined),
                title: Text('No se han detectado micrófonos')),
          for (final mic in microphones)
            Card(
                child: ListTile(
              title: Text(mic.name.isEmpty ? mic.id : mic.name),
              subtitle: Text(mic.room ?? 'Sin estancia'),
              trailing: DropdownButton<String>(
                value: mic.room,
                hint: const Text('Asignar'),
                items: controller.session!.rooms
                    .map((r) => DropdownMenuItem(
                        value: r.id ?? r.name, child: Text(r.name)))
                    .toList(),
                onChanged: (room) {
                  if (room != null)
                    controller.assignMicrophone(mic.id, room,
                        (operation) => _confirmOperation(context, operation));
                },
              ),
            )),
          for (final room in controller.session!.rooms)
            OutlinedButton.icon(
              onPressed: () async {
                final passed = await controller.testVoice(room.id ?? room.name,
                    (operation) => _confirmOperation(context, operation));
                if (context.mounted)
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(passed
                          ? 'Prueba de voz correcta'
                          : 'La prueba de voz ha fallado')));
              },
              icon: const Icon(Icons.campaign_outlined),
              label: Text('Probar voz · ${room.name}'),
            ),
        ]));
  }
}

class _CheckStep extends StatelessWidget {
  const _CheckStep({required this.controller});
  final InstallerController controller;
  @override
  Widget build(BuildContext context) {
    final c = controller.finalCheck;
    return _StepFrame(
        title: t('install.p12'),
        onBack: () => controller.goTo(InstallStep.voice,
            (operation) => _confirmOperation(context, operation)),
        onNext: c?.canHandover == true
            ? () => controller.complete(InstallStep.check,
                (operation) => _confirmOperation(context, operation))
            : null,
        nextLabel: t('install.toHandover'),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FilledButton.icon(
              onPressed: () => controller.runCheck(
                  (operation) => _confirmOperation(context, operation)),
              icon: const Icon(Icons.fact_check),
              label: Text(t('install.runCheck'))),
          OutlinedButton.icon(
              onPressed: () => _showHistory(context),
              icon: const Icon(Icons.history),
              label: const Text('Historial y deshacer')),
          const SizedBox(height: 12),
          if (c != null) ...[
            _checkRow(t('install.block.unavailable'), c.unresponsive == 0,
                '${c.unresponsive}'),
            _checkRow(t('install.block.unassigned'), c.unassigned == 0,
                '${c.unassigned}'),
            _checkRow(t('install.block.microphones'), c.micsUnassigned == 0,
                '${c.micsUnassigned}'),
            _checkRow(t('install.block.loops'), c.activeLoops == 0,
                '${c.activeLoops}'),
            _checkRow(t('install.block.backup'),
                c.freshBackup && c.backupVerified && c.automaticBackups, ''),
            const Divider(),
            _checkRow(
                t('install.alarmInfo'), c.alarmConfigured, c.alarmMessage),
            OutlinedButton.icon(
                onPressed: () => controller.backupAndRecheck(
                    (operation) => _confirmOperation(context, operation)),
                icon: const Icon(Icons.backup),
                label: Text(t('install.backupNow'))),
          ],
        ]));
  }

  Future<void> _showHistory(BuildContext context) async {
    await controller.loadHistory();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
        context: context,
        builder: (sheetContext) => SafeArea(
              child: ListView(children: [
                const ListTile(title: Text('Historial de operaciones')),
                for (final record in controller.operations)
                  ListTile(
                    title: Text(
                        record.summary.isEmpty ? record.kind : record.summary),
                    subtitle: Text(record.kind),
                    trailing: record.undoable
                        ? TextButton(
                            onPressed: () async {
                              Navigator.pop(sheetContext);
                              await controller.undo(
                                  record,
                                  (operation) =>
                                      _confirmOperation(context, operation));
                            },
                            child: const Text('Deshacer'))
                        : null,
                  ),
              ]),
            ));
  }

  Widget _checkRow(String label, bool ok, String value) => ListTile(
      leading: Icon(ok ? Icons.check_circle : Icons.error_outline,
          color: ok ? Colors.green : Colors.orange),
      title: Text(label),
      trailing: Text(value));
}

class _HandoverStep extends StatefulWidget {
  const _HandoverStep({required this.controller});
  final InstallerController controller;
  @override
  State<_HandoverStep> createState() => _HandoverStepState();
}

class _HandoverStepState extends State<_HandoverStep> {
  @override
  Widget build(BuildContext context) {
    final invitation = widget.controller.ownerInvitation;
    return _StepFrame(
        title: t('install.p13'),
        onBack: invitation == null
            ? () => widget.controller.goTo(InstallStep.check,
                (operation) => _confirmOperation(context, operation))
            : null,
        onNext: invitation == null
            ? () => widget.controller
                .handover((operation) => _confirmOperation(context, operation))
            : null,
        nextLabel:
            invitation == null ? t('install.handover') : 'Pendiente del dueño',
        child: Column(children: [
          if (invitation == null) ...[
            Text(t('install.handoverWarning')),
            const SizedBox(height: 12),
            const Text(
                'El soporte queda desactivado. Solo el dueño podrá activarlo después y revocarlo.'),
          ] else ...[
            Text(t('install.ownerScan'), textAlign: TextAlign.center),
            const SizedBox(height: 20),
            Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(data: invitation.deepLink, size: 240)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
              OutlinedButton(
                  onPressed: () => widget.controller.handover(
                      (operation) => _confirmOperation(context, operation),
                      replace: true),
                  child: const Text('Reemplazar invitación')),
              OutlinedButton(
                  onPressed: () => widget.controller.revokeHandover(
                      (operation) => _confirmOperation(context, operation)),
                  child: const Text('Revocar')),
              OutlinedButton(
                  onPressed: widget.controller.refreshHandover,
                  child: const Text('Comprobar aceptación')),
            ]),
            Text(t('install.ownerMemoryOnly'),
                style: sans(12, color: AureColors.gris),
                textAlign: TextAlign.center),
          ],
        ]));
  }
}
