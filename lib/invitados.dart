import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';

import 'ha/ha_home.dart';
import 'i18n.dart';
import 'theme.dart';
import 'utils.dart';
import 'widgets/avisos.dart';
import 'widgets/common.dart';
import 'widgets/hoja.dart';

class InvitacionQr {
  const InvitacionQr({required this.issuer, required this.code});

  final Uri issuer;
  final String code;
}

class SesionInvitado {
  const SesionInvitado({
    required this.issuer,
    required this.token,
    required this.expiresAt,
    required this.areas,
    required this.scopes,
  });

  final Uri issuer;
  final String token;
  final DateTime expiresAt;
  final List<String> areas;
  final List<String> scopes;

  bool get caducada => !expiresAt.isAfter(DateTime.now());
}

class ResultadoCanje {
  const ResultadoCanje({this.sesion, this.error});

  final SesionInvitado? sesion;
  final String? error;
}

/// Invitaciones Auré v2. El código de un solo uso solo existe en memoria hasta
/// el canje; el almacenamiento persistente contiene exclusivamente la sesión.
class Invitados {
  Invitados._();

  // El cliente v2 queda preparado, pero no se ofrece hasta que el gateway
  // seguro haya sido desplegado y verificado con autorización explícita.
  static const nuevasInvitacionesHabilitadas = false;

  static const _almacen = FlutterSecureStorage();
  static const _prefijo = 'guest_v2_';
  static const _clavesLegacy = {
    'invitado_hasta',
    'invitado_areas',
    'invitado_nombre',
    'invitado_codigo',
  };

  static bool issuerValido(Uri uri) {
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.fragment.isNotEmpty) {
      return false;
    }
    if (uri.path.isNotEmpty && uri.path != '/') return false;
    if (uri.hasQuery) return false;
    final puerto = uri.hasPort ? uri.port : 443;
    return const {443, 8443, 10000}.contains(puerto);
  }

  /// Solo admite exactamente aure://guest/redeem?v=2&issuer=...&code=...
  static InvitacionQr? leerQr(String texto) {
    final uri = Uri.tryParse(texto.trim());
    if (uri == null || uri.scheme != 'aure' || uri.host != 'guest' || uri.path != '/redeem') return null;
    if (uri.userInfo.isNotEmpty || uri.fragment.isNotEmpty || uri.hasPort) return null;
    if (uri.queryParametersAll.length != 3 || uri.queryParametersAll.keys.toSet().difference({'v', 'issuer', 'code'}).isNotEmpty) {
      return null;
    }
    if (uri.queryParametersAll.values.any((v) => v.length != 1)) return null;
    if (uri.queryParameters['v'] != '2') return null;
    final code = uri.queryParameters['code'] ?? '';
    if (!RegExp(r'^[A-Za-z0-9_-]{40,64}$').hasMatch(code)) return null;
    final issuer = Uri.tryParse(uri.queryParameters['issuer'] ?? '');
    if (issuer == null || !issuerValido(issuer)) return null;
    final normalizado = issuer.path == '/' ? issuer.replace(path: '') : issuer;
    return InvitacionQr(issuer: normalizado, code: code);
  }

  static bool esQrLegacy(String texto) {
    final uri = Uri.tryParse(texto.trim());
    if (uri == null || uri.scheme != 'aure') return false;
    final q = uri.queryParameters;
    return uri.host == 'invitado' || q.containsKey('u') || q.containsKey('p') || q.containsKey('clave');
  }

  static Future<ResultadoCanje> canjear(InvitacionQr invitacion, {http.Client? client}) async {
    final propio = client == null;
    final c = client ?? http.Client();
    try {
      final request = http.Request('POST', invitacion.issuer.resolve('/v1/guest-invitations/redeem'))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({'code': invitacion.code});
      final streamed = await c.send(request).timeout(const Duration(seconds: 10));
      final response = await http.Response.fromStream(streamed);
      if (response.isRedirect) return ResultadoCanje(error: t('inv.redireccion'));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return ResultadoCanje(error: response.statusCode == 401 || response.statusCode == 404
            ? t('inv.codigoInvalido')
            : t('error.respuesta', {'c': '${response.statusCode}'}));
      }
      final root = jsonDecode(response.body);
      if (root is! Map || root['session'] is! Map || root['token'] is! String) {
        return ResultadoCanje(error: t('conectar.fallo'));
      }
      final datos = Map<String, dynamic>.from(root['session'] as Map);
      final expires = (datos['expires_at'] as num?)?.toInt();
      final token = root['token'].toString();
      final areas = (datos['areas'] as List?)?.map((e) => e.toString()).toList(growable: false);
      final scopes = (datos['scopes'] as List?)?.map((e) => e.toString()).toList(growable: false);
      if (expires == null || token.isEmpty || areas == null || scopes == null) {
        return ResultadoCanje(error: t('conectar.fallo'));
      }
      final sesion = SesionInvitado(
        issuer: invitacion.issuer,
        token: token,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(expires * 1000, isUtc: true),
        areas: areas,
        scopes: scopes,
      );
      if (sesion.caducada) return ResultadoCanje(error: t('inv.caducadoTuyo'));
      return ResultadoCanje(sesion: sesion);
    } on FormatException {
      return ResultadoCanje(error: t('conectar.fallo'));
    } catch (_) {
      return ResultadoCanje(error: t('error.conexion'));
    } finally {
      if (propio) c.close();
    }
  }

  static Future<void> guardarSesion(SesionInvitado sesion) async {
    await borrarLegacy();
    await _almacen.write(key: '${_prefijo}issuer', value: sesion.issuer.toString());
    await _almacen.write(key: '${_prefijo}token', value: sesion.token);
    await _almacen.write(key: '${_prefijo}expires', value: '${sesion.expiresAt.toUtc().millisecondsSinceEpoch ~/ 1000}');
    await _almacen.write(key: '${_prefijo}areas', value: jsonEncode(sesion.areas));
    await _almacen.write(key: '${_prefijo}scopes', value: jsonEncode(sesion.scopes));
  }

  static Future<SesionInvitado?> sesion() async {
    final issuer = Uri.tryParse(await _almacen.read(key: '${_prefijo}issuer') ?? '');
    final token = await _almacen.read(key: '${_prefijo}token');
    final expires = int.tryParse(await _almacen.read(key: '${_prefijo}expires') ?? '');
    if (issuer == null || !issuerValido(issuer) || token == null || token.isEmpty || expires == null) return null;
    try {
      final areas = (jsonDecode(await _almacen.read(key: '${_prefijo}areas') ?? '[]') as List)
          .map((e) => e.toString())
          .toList(growable: false);
      final scopes = (jsonDecode(await _almacen.read(key: '${_prefijo}scopes') ?? '[]') as List)
          .map((e) => e.toString())
          .toList(growable: false);
      return SesionInvitado(
        issuer: issuer,
        token: token,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(expires * 1000, isUtc: true),
        areas: areas,
        scopes: scopes,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> borrarLegacy() async {
    for (final key in _clavesLegacy) {
      await _almacen.delete(key: key);
    }
  }

  /// Logout remoto best effort; la sesión local se elimina incluso sin red.
  static Future<void> cerrarSesion({http.Client? client}) async {
    final actual = await sesion();
    if (actual != null) {
      final propio = client == null;
      final c = client ?? http.Client();
      try {
        await c
            .post(
              actual.issuer.resolve('/v1/guest/session/logout'),
              headers: {'Authorization': 'Bearer ${actual.token}', 'Content-Type': 'application/json'},
              body: '{}',
            )
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // La revocación local no depende de la disponibilidad del gateway.
      } finally {
        if (propio) c.close();
      }
    }
    for (final suffix in const ['issuer', 'token', 'expires', 'areas', 'scopes', 'code']) {
      await _almacen.delete(key: '$_prefijo$suffix');
    }
    await borrarLegacy();
  }
}

String _fechaCorta(DateTime d) => '${fechaLarga(d.toLocal())} · ${hora(d.toLocal())}';

Future<void> abrirInvitados(BuildContext context, HaHome home) async {
  await abrirHoja<void>(context, builder: (_) {
    return StatefulBuilder(builder: (context, refrescar) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AsaHoja(),
            Text(t('inv.titulo'), style: serif(26)),
            const SizedBox(height: 4),
            Text(t('inv.explica'), style: sans(13, color: AureColors.gris)),
            const SizedBox(height: 16),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: home.listarInvitaciones(),
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator(strokeWidth: 1.5));
                if (snap.data!.isEmpty) return Text(t('inv.ninguno'), style: sans(14, color: AureColors.grisOscuro));
                return Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final inv in snap.data!) _tarjetaInvitacion(context, home, inv, () => refrescar(() {})),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            Pressable(
              label: t('inv.nuevo'),
              onTap: () async {
                await _nuevoInvitado(context, home);
                refrescar(() {});
              },
              child: Container(
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AureColors.dorado, borderRadius: BorderRadius.circular(30)),
                child: Text(t('inv.nuevo'), style: sans(16, weight: FontWeight.w600, color: AureColors.negro)),
              ),
            ),
          ],
        ),
      );
    });
  });
}

Widget _tarjetaInvitacion(
  BuildContext context,
  HaHome home,
  Map<String, dynamic> inv,
  VoidCallback refrescar,
) {
  final id = (inv['id'] ?? inv['invitation_id'] ?? '').toString();
  var estado = (inv['status'] ?? inv['state'] ?? '').toString();
  final expires = (inv['expires_at'] as num?)?.toInt();
  final hasta = expires == null ? null : DateTime.fromMillisecondsSinceEpoch(expires * 1000, isUtc: true);
  if (estado.isEmpty) {
    if (inv['revoked_at'] != null) {
      estado = 'revoked';
    } else if (hasta != null && !hasta.isAfter(DateTime.now())) {
      estado = 'expired';
    } else if (inv['redeemed_at'] != null) {
      estado = 'redeemed';
    } else {
      estado = 'active';
    }
  }
  return Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
    decoration: aureCard(radius: 16),
    child: Row(children: [
      const Icon(Icons.person_outline, color: AureColors.dorado),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('inv.estado.$estado'), style: sans(15, weight: FontWeight.w500)),
          if (hasta != null) Text(t('inv.hasta', {'f': _fechaCorta(hasta)}), style: sans(12, color: AureColors.gris)),
        ]),
      ),
      if (id.isNotEmpty && estado != 'expired' && estado != 'revoked')
        IconButton(
          tooltip: t('inv.quitar'),
          onPressed: () async {
            final ok = await home.revocarInvitacion(id);
            if (ok) refrescar();
          },
          icon: const Icon(Icons.delete_outline, color: AureColors.gris),
        ),
    ]),
  );
}

Future<void> _nuevoInvitado(BuildContext context, HaHome home) async {
  const duraciones = [
    (Duration(hours: 24), 'inv.1dia'),
    (Duration(days: 3), 'inv.3dias'),
    (Duration(days: 7), 'inv.semana'),
    (Duration(days: 30), 'inv.mes'),
  ];
  const scopesDisponibles = [
    ('light', 'inv.scope.luces'),
    ('climate', 'inv.scope.clima'),
    ('cover', 'inv.scope.persianas'),
    ('music', 'inv.scope.musica'),
    ('tv', 'inv.scope.tele'),
  ];
  var duracion = duraciones.first.$1;
  final elegidas = <String>{};
  final scopes = scopesDisponibles.map((s) => s.$1).toSet();
  String? validacion;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setD) => AlertDialog(
        backgroundColor: AureColors.panelAlto,
        title: Text(t('inv.nuevo'), style: serif(24)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('inv.cuanto'), style: sans(13, color: AureColors.dorado)),
            Wrap(spacing: 8, children: [
              for (final d in duraciones)
                ChoiceChip(
                  label: Text(t(d.$2), style: sans(13)),
                  selected: duracion == d.$1,
                  onSelected: (_) => setD(() => duracion = d.$1),
                ),
            ]),
            const SizedBox(height: 16),
            Text(t('inv.estancias'), style: sans(13, color: AureColors.dorado)),
            Wrap(spacing: 8, children: [
              for (final a in home.areas)
                FilterChip(
                  label: Text(a.name, style: sans(13)),
                  selected: elegidas.contains(a.id),
                  onSelected: (v) => setD(() => v ? elegidas.add(a.id) : elegidas.remove(a.id)),
                ),
            ]),
            const SizedBox(height: 16),
            Text(t('inv.permisos'), style: sans(13, color: AureColors.dorado)),
            Wrap(spacing: 8, children: [
              for (final s in scopesDisponibles)
                FilterChip(
                  label: Text(t(s.$2), style: sans(13)),
                  selected: scopes.contains(s.$1),
                  onSelected: (v) => setD(() => v ? scopes.add(s.$1) : scopes.remove(s.$1)),
                ),
            ]),
            if (validacion != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(validacion!, style: sans(12, color: Colors.redAccent))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('comun.cancelar'))),
          TextButton(
            onPressed: () {
              if (elegidas.isEmpty || scopes.isEmpty) {
                setD(() => validacion = t('inv.seleccionObligatoria'));
              } else {
                Navigator.pop(c, true);
              }
            },
            child: Text(t('inv.crear')),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final creado = await home.crearInvitacion(
    areas: elegidas.toList(growable: false),
    scopes: scopes.toList(growable: false),
    ttlSeconds: duracion.inSeconds,
  );
  if (!context.mounted) return;
  final qr = (creado?['qr'] ?? creado?['qr_uri'] ?? creado?['uri'])?.toString();
  if (qr == null || Invitados.leerQr(qr) == null) {
    Avisos.mostrar(context, t('inv.error'), icono: Icons.error_outline);
    return;
  }
  await abrirHoja<void>(context, builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const AsaHoja(),
          Text(t('inv.listo'), style: serif(24), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AureColors.crema, borderRadius: BorderRadius.circular(22)),
            child: QrImageView(data: qr, size: 230, backgroundColor: AureColors.crema),
          ),
          const SizedBox(height: 10),
          Text(t('inv.qrExplica'), textAlign: TextAlign.center, style: sans(13, color: AureColors.gris)),
        ]),
      ));
}
