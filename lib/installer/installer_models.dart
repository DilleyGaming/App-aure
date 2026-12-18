import 'package:unorm_dart/unorm_dart.dart' as unorm;

enum InstallStep { connect, home, rooms, devices, voice, check, handover }

enum HomeKind { apartment, house, villa }

enum InstallBlocker {
  unresponsive,
  unassigned,
  micsUnassigned,
  activeLoops,
  backupFailure,
}

String normalizeInstallText(String value) => unorm.nfc(value.trim());
List<String> normalizeAliases(Iterable<String> values) {
  final seen = <String>{};
  return [
    for (final raw in values)
      if (normalizeInstallText(raw).isNotEmpty &&
          seen.add(normalizeInstallText(raw).toLowerCase()))
        normalizeInstallText(raw),
  ];
}

class BoxQrPayload {
  const BoxQrPayload({
    required this.baseUrl,
    required this.boxId,
    required this.claimCode,
    required this.fingerprint,
  });
  final Uri baseUrl;
  final String boxId;
  final String claimCode;
  final String fingerprint;
}

/// Trust material is deliberately separate from remotely mutable progress.
class InstallConnection {
  const InstallConnection({
    required this.baseUrl,
    required this.boxId,
    required this.fingerprint,
  });
  final String baseUrl;
  final String boxId;
  final String fingerprint;
  Map<String, dynamic> toJson() => {
        'base_url': baseUrl,
        'box_id': boxId,
        'sha256_fingerprint': fingerprint,
      };
  factory InstallConnection.fromJson(Map<String, dynamic> json) =>
      InstallConnection(
        baseUrl: json['base_url']?.toString() ?? '',
        boxId: json['box_id']?.toString() ?? '',
        fingerprint: json['sha256_fingerprint']?.toString() ?? '',
      );
}

class PreparedInstallOperation {
  const PreparedInstallOperation({
    required this.id,
    required this.confirmationToken,
    required this.summary,
    required this.message,
    this.kind = '',
  });
  final String id;
  final String confirmationToken;
  final String summary;
  final String message;
  final String kind;
  factory PreparedInstallOperation.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? json['operation_id']?.toString() ?? '';
    final token = json['confirmation_token']?.toString() ?? '';
    final message = json['message']?.toString() ?? '';
    if (id.isEmpty || token.isEmpty || message.isEmpty) {
      throw const FormatException('invalid prepared operation');
    }
    return PreparedInstallOperation(
      id: id,
      confirmationToken: token,
      summary: json['summary']?.toString() ?? message,
      message: message,
      kind: json['kind']?.toString() ?? '',
    );
  }
}

class InstallOperationRecord {
  const InstallOperationRecord({
    required this.id,
    required this.kind,
    required this.summary,
    required this.createdAt,
    required this.undoable,
    this.undoReceipt,
  });
  final String id;
  final String kind;
  final String summary;
  final DateTime? createdAt;
  final bool undoable;
  final String? undoReceipt;
  factory InstallOperationRecord.fromJson(Map<String, dynamic> json) =>
      InstallOperationRecord(
        id: json['id']?.toString() ?? '',
        kind: json['kind']?.toString() ?? '',
        summary: json['summary']?.toString() ?? '',
        createdAt: _serverTime(json['created_at']),
        undoable: json['undoable'] == true,
        undoReceipt: json['undo_receipt']?.toString(),
      );
}

class InstallRoom {
  const InstallRoom({
    required this.name,
    this.id,
    this.aliases = const [],
    this.applied = false,
  });
  final String? id;
  final String name;
  final List<String> aliases;
  final bool applied;
  InstallRoom normalized() => InstallRoom(
        id: id,
        name: normalizeInstallText(name),
        aliases: normalizeAliases(aliases),
        applied: applied,
      );
  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'name': normalizeInstallText(name),
        'aliases': normalizeAliases(aliases),
        'applied': applied,
      };
  factory InstallRoom.fromJson(Map<String, dynamic> json) => InstallRoom(
        id: json['id']?.toString() ?? json['area_id']?.toString(),
        name: normalizeInstallText(json['name']?.toString() ?? ''),
        aliases: normalizeAliases((json['aliases'] as List? ?? const [])
            .map((value) => value.toString())),
        applied: json['applied'] == true,
      );
}

class InstallDevice {
  const InstallDevice({
    required this.id,
    required this.name,
    required this.protocol,
    this.room,
    this.aliases = const [],
    this.available = true,
    this.kind,
    this.applied = false,
    this.isMicrophone = false,
  });
  final String id;
  final String name;
  final String protocol;
  final String? room;
  final List<String> aliases;
  final bool available;
  final String? kind;
  final bool applied;
  final bool isMicrophone;
  InstallDevice copyWith({
    String? name,
    String? room,
    List<String>? aliases,
    String? kind,
    bool? applied,
    bool? available,
  }) =>
      InstallDevice(
        id: id,
        name: name ?? this.name,
        protocol: protocol,
        room: room ?? this.room,
        aliases: aliases ?? this.aliases,
        available: available ?? this.available,
        kind: kind ?? this.kind,
        applied: applied ?? this.applied,
        isMicrophone: isMicrophone,
      );
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': normalizeInstallText(name),
        'protocol': protocol,
        'room': room,
        'aliases': normalizeAliases(aliases),
        'available': available,
        'kind': kind,
        'applied': applied,
        'is_microphone': isMicrophone,
      };
  factory InstallDevice.fromJson(Map<String, dynamic> json) => InstallDevice(
        id: json['id']?.toString() ?? json['entity_id']?.toString() ?? '',
        name: normalizeInstallText(json['name']?.toString() ?? ''),
        protocol: json['protocol']?.toString() ?? 'unknown',
        room: json['room']?.toString() ?? json['area_id']?.toString(),
        aliases: normalizeAliases((json['aliases'] as List? ?? const [])
            .map((value) => value.toString())),
        available: json['available'] != false,
        kind: json['kind']?.toString() ?? json['classification']?.toString(),
        applied: json['applied'] == true,
        isMicrophone:
            json['is_microphone'] == true || json['kind'] == 'microphone',
      );
}

class InstallDiagnostics {
  const InstallDiagnostics({
    this.templateOk = false,
    this.internetOk = false,
    this.clockOk = false,
    this.timezoneOk = false,
    this.templateVersion = '',
    this.timezone = '',
  });
  final bool templateOk;
  final bool internetOk;
  final bool clockOk;
  final bool timezoneOk;
  final String templateVersion;
  final String timezone;
  bool get requiredOk => templateOk && internetOk && clockOk && timezoneOk;
  factory InstallDiagnostics.fromJson(Map<String, dynamic> json) =>
      InstallDiagnostics(
        templateOk: json['template'] == true || json['template_ok'] == true,
        internetOk: json['internet'] == true || json['internet_ok'] == true,
        clockOk: json['clock'] == true || json['clock_ok'] == true,
        timezoneOk: json['timezone_ok'] == true,
        templateVersion: json['template_version']?.toString() ?? '',
        timezone: json['timezone']?.toString() ?? '',
      );
  Map<String, dynamic> toJson() => {
        'template_ok': templateOk,
        'internet_ok': internetOk,
        'clock_ok': clockOk,
        'timezone_ok': timezoneOk,
        'template_version': templateVersion,
        'timezone': timezone,
      };
}

class InstallCheck {
  const InstallCheck({
    this.unresponsive = 0,
    this.unassigned = 0,
    this.micsUnassigned = 0,
    this.activeLoops = 0,
    this.freshBackup = false,
    this.backupVerified = false,
    this.automaticBackups = false,
    this.alarmConfigured = false,
    this.alarmMessage = 'No configurada todavía',
    this.diagnosticsOk = true,
  });
  final int unresponsive;
  final int unassigned;
  final int micsUnassigned;
  final int activeLoops;
  final bool freshBackup;
  final bool backupVerified;
  final bool automaticBackups;
  final bool alarmConfigured;
  final String alarmMessage;
  final bool diagnosticsOk;
  Set<InstallBlocker> get blockers => {
        if (unresponsive > 0) InstallBlocker.unresponsive,
        if (unassigned > 0) InstallBlocker.unassigned,
        if (micsUnassigned > 0) InstallBlocker.micsUnassigned,
        if (activeLoops > 0) InstallBlocker.activeLoops,
        if (!freshBackup || !backupVerified || !automaticBackups)
          InstallBlocker.backupFailure,
      };
  // Diagnostics are a prerequisite checked independently; the contractual
  // finalization blocker taxonomy above must remain exactly these five kinds.
  bool get canHandover => diagnosticsOk && blockers.isEmpty;
  factory InstallCheck.fromJson(Map<String, dynamic> json) {
    // P12 is returned as a full finalization document, not loose result fields.
    final root = json['finalization'] is Map
        ? Map<String, dynamic>.from(json['finalization'] as Map)
        : json;
    final counts = root['counts'] is Map
        ? Map<String, dynamic>.from(root['counts'] as Map)
        : root;
    final backup = root['backup'] is Map
        ? Map<String, dynamic>.from(root['backup'] as Map)
        : root;
    final alarm = root['alarm'] is Map
        ? Map<String, dynamic>.from(root['alarm'] as Map)
        : <String, dynamic>{};
    return InstallCheck(
      unresponsive: (counts['unresponsive'] as num?)?.toInt() ?? 0,
      unassigned: (counts['unassigned'] as num?)?.toInt() ?? 0,
      micsUnassigned: (counts['mics_unassigned'] as num?)?.toInt() ?? 0,
      activeLoops: (counts['active_loops'] as num?)?.toInt() ?? 0,
      freshBackup: backup['fresh'] == true || backup['fresh_backup'] == true,
      backupVerified:
          backup['verified'] == true || backup['backup_verified'] == true,
      automaticBackups:
          backup['automatic'] == true || backup['automatic_backups'] == true,
      alarmConfigured: alarm['configured'] == true,
      alarmMessage: alarm['message']?.toString() ?? 'No configurada todavía',
      diagnosticsOk: root['diagnostics_ok'] != false,
    );
  }
}

class OwnerInvitation {
  const OwnerInvitation({
    required this.version,
    required this.baseUrl,
    required this.boxId,
    required this.token,
  });
  final int version;
  final Uri baseUrl;
  final String boxId;
  final String token;
  String get deepLink => Uri(
        scheme: 'aure-owner',
        host: 'claim',
        queryParameters: {
          'v': '$version',
          'base_url': baseUrl.toString(),
          'box_id': boxId,
          'token': token,
        },
      ).toString();
  factory OwnerInvitation.fromJson(Map<String, dynamic> json) =>
      OwnerInvitation(
        version: (json['version'] as num?)?.toInt() ?? 1,
        baseUrl: Uri.parse(json['base_url']?.toString() ?? ''),
        boxId: json['box_id']?.toString() ?? '',
        token: json['token']?.toString() ?? '',
      );
}

OwnerInvitation parseOwnerInvitation(String raw) {
  final uri = Uri.tryParse(raw);
  const keys = {'v', 'base_url', 'box_id', 'token'};
  if (uri == null ||
      uri.scheme != 'aure-owner' ||
      uri.host != 'claim' ||
      uri.queryParametersAll.keys.toSet().difference(keys).isNotEmpty ||
      !uri.queryParameters.keys.toSet().containsAll(keys) ||
      uri.queryParametersAll.values.any((v) => v.length != 1)) {
    throw const FormatException('invalid owner invitation');
  }
  final base = Uri.tryParse(uri.queryParameters['base_url']!);
  final version = int.tryParse(uri.queryParameters['v']!);
  if (version != 1 ||
      base == null ||
      base.scheme != 'https' ||
      uri.queryParameters['box_id']!.isEmpty ||
      uri.queryParameters['token']!.isEmpty) {
    throw const FormatException('invalid owner invitation');
  }
  return OwnerInvitation(
      version: version!,
      baseUrl: base,
      boxId: uri.queryParameters['box_id']!,
      token: uri.queryParameters['token']!);
}

class InstallSession {
  const InstallSession({
    required this.id,
    this.revision = 0,
    this.step = InstallStep.connect,
    this.completed = const {},
    this.pending = const {},
    this.homeName = '',
    this.country = 'ES',
    this.language = 'es',
    this.kind = HomeKind.apartment,
    this.location = '',
    this.rooms = const [],
    this.devices = const [],
    this.diagnostics = const InstallDiagnostics(),
    this.check,
    this.handoverPending = false,
    this.ownerClaimed = false,
    this.updatedAt,
  });
  final String id;
  final int revision;
  final InstallStep step;
  final Set<InstallStep> completed;
  final Set<InstallStep> pending;
  final String homeName;
  final String country;
  final String language;
  final HomeKind kind;
  final String location;
  final List<InstallRoom> rooms;
  final List<InstallDevice> devices;
  final InstallDiagnostics diagnostics;
  final InstallCheck? check;
  final bool handoverPending;
  final bool ownerClaimed;
  final DateTime? updatedAt;
  InstallSession copyWith({
    int? revision,
    InstallStep? step,
    Set<InstallStep>? completed,
    Set<InstallStep>? pending,
    String? homeName,
    String? country,
    String? language,
    HomeKind? kind,
    String? location,
    List<InstallRoom>? rooms,
    List<InstallDevice>? devices,
    InstallDiagnostics? diagnostics,
    InstallCheck? check,
    bool? handoverPending,
    bool? ownerClaimed,
    DateTime? updatedAt,
  }) =>
      InstallSession(
        id: id,
        revision: revision ?? this.revision,
        step: step ?? this.step,
        completed: completed ?? this.completed,
        pending: pending ?? this.pending,
        homeName: homeName ?? this.homeName,
        country: country ?? this.country,
        language: language ?? this.language,
        kind: kind ?? this.kind,
        location: location ?? this.location,
        rooms: rooms ?? this.rooms,
        devices: devices ?? this.devices,
        diagnostics: diagnostics ?? this.diagnostics,
        check: check ?? this.check,
        handoverPending: handoverPending ?? this.handoverPending,
        ownerClaimed: ownerClaimed ?? this.ownerClaimed,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  Map<String, dynamic> toProgressDocument() => {
        'id': id,
        'step': step.name,
        'completed': completed.map((v) => v.name).toList(),
        'pending': pending.map((v) => v.name).toList(),
        'home_name': normalizeInstallText(homeName),
        'country': country,
        'language': language,
        'kind': kind.name,
        'location': normalizeInstallText(location),
        'rooms': rooms.map((v) => v.toJson()).toList(),
      };
  Map<String, dynamic> toJson() => {
        ...toProgressDocument(),
        'revision': revision,
        'devices': devices.map((v) => v.toJson()).toList(),
        'diagnostics': diagnostics.toJson(),
        'handover_pending': handoverPending,
        'owner_claimed': ownerClaimed,
        if (updatedAt != null)
          'updated_at': updatedAt!.millisecondsSinceEpoch / 1000,
      };
  factory InstallSession.fromJson(Map<String, dynamic> json) {
    T enumValue<T extends Enum>(List<T> values, dynamic raw, T fallback) =>
        values.where((v) => v.name == raw).firstOrNull ?? fallback;
    Set<InstallStep> steps(dynamic raw) => (raw as List? ?? const [])
        .map((v) => enumValue(InstallStep.values, v, InstallStep.connect))
        .toSet();
    final progress = json['progress'] is Map
        ? Map<String, dynamic>.from(json['progress'] as Map)
        : json;
    final inventory = json['inventory'] is Map
        ? Map<String, dynamic>.from(json['inventory'] as Map)
        : json;
    final diag = json['diagnostics'] is Map
        ? Map<String, dynamic>.from(json['diagnostics'] as Map)
        : <String, dynamic>{};
    final finalization = json['finalization'];
    return InstallSession(
      id: json['id']?.toString() ??
          json['box_id']?.toString() ??
          progress['id']?.toString() ??
          '',
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      step:
          enumValue(InstallStep.values, progress['step'], InstallStep.connect),
      completed: steps(progress['completed']),
      pending: steps(progress['pending']),
      homeName: normalizeInstallText(progress['home_name']?.toString() ?? ''),
      country: progress['country']?.toString() ?? 'ES',
      language: progress['language']?.toString() ?? 'es',
      kind: enumValue(HomeKind.values, progress['kind'], HomeKind.apartment),
      location: normalizeInstallText(progress['location']?.toString() ?? ''),
      rooms: (progress['rooms'] as List? ??
              inventory['rooms'] as List? ??
              const [])
          .whereType<Map>()
          .map((v) => InstallRoom.fromJson(Map<String, dynamic>.from(v)))
          .toList(),
      devices: (inventory['devices'] as List? ?? const [])
          .whereType<Map>()
          .map((v) => InstallDevice.fromJson(Map<String, dynamic>.from(v)))
          .toList(),
      diagnostics: InstallDiagnostics.fromJson(diag),
      check: finalization is Map
          ? InstallCheck.fromJson({'finalization': finalization})
          : null,
      handoverPending: json['handover_pending'] == true,
      ownerClaimed: json['owner_claimed'] == true,
      updatedAt: _serverTime(json['updated_at']),
    );
  }
}

DateTime? _serverTime(dynamic value) {
  if (value is num)
    return DateTime.fromMillisecondsSinceEpoch((value * 1000).round(),
        isUtc: true);
  return DateTime.tryParse(value?.toString() ?? '')?.toUtc();
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
