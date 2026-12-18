enum InstallStep { connect, home, rooms, devices, voice, check, handover }

enum HomeKind { apartment, house, villa }

enum InstallBlocker {
  unresponsive,
  unassigned,
  micsUnassigned,
  activeLoops,
  backupFailure,
}

class BoxQrPayload {
  const BoxQrPayload({
    required this.baseUrl,
    required this.boxId,
    required this.claimCode,
  });

  final Uri baseUrl;
  final String boxId;
  final String claimCode;
}

class PreparedInstallOperation {
  const PreparedInstallOperation({
    required this.id,
    required this.confirmationToken,
    required this.summary,
    required this.message,
  });

  final String id;
  final String confirmationToken;
  final String summary;
  final String message;

  factory PreparedInstallOperation.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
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
    );
  }
}

class InstallRoom {
  const InstallRoom({
    required this.name,
    this.aliases = const [],
    this.applied = false,
  });

  final String name;
  final List<String> aliases;
  final bool applied;

  Map<String, dynamic> toJson() => {
        'name': name,
        'aliases': aliases,
        'applied': applied,
      };

  factory InstallRoom.fromJson(Map<String, dynamic> json) => InstallRoom(
        name: json['name']?.toString() ?? '',
        aliases: (json['aliases'] as List? ?? const [])
            .map((value) => value.toString())
            .toList(),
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
  });

  final String id;
  final String name;
  final String protocol;
  final String? room;
  final List<String> aliases;
  final bool available;
  final String? kind;
  final bool applied;

  InstallDevice copyWith({
    String? name,
    String? room,
    List<String>? aliases,
    String? kind,
    bool? applied,
  }) =>
      InstallDevice(
        id: id,
        name: name ?? this.name,
        protocol: protocol,
        room: room ?? this.room,
        aliases: aliases ?? this.aliases,
        available: available,
        kind: kind ?? this.kind,
        applied: applied ?? this.applied,
      );

  factory InstallDevice.fromJson(Map<String, dynamic> json) => InstallDevice(
        id: json['id']?.toString() ?? json['entity_id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        protocol: json['protocol']?.toString() ?? 'unknown',
        room: json['room']?.toString(),
        aliases: (json['aliases'] as List? ?? const [])
            .map((value) => value.toString())
            .toList(),
        available: json['available'] != false,
        kind: json['kind']?.toString(),
        applied: json['applied'] == true,
      );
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

  Set<InstallBlocker> get blockers => {
        if (unresponsive > 0) InstallBlocker.unresponsive,
        if (unassigned > 0) InstallBlocker.unassigned,
        if (micsUnassigned > 0) InstallBlocker.micsUnassigned,
        if (activeLoops > 0) InstallBlocker.activeLoops,
        if (!freshBackup || !backupVerified || !automaticBackups)
          InstallBlocker.backupFailure,
      };

  bool get canHandover => blockers.isEmpty;

  factory InstallCheck.fromJson(Map<String, dynamic> json) {
    final alarm = json['alarm'] is Map
        ? Map<String, dynamic>.from(json['alarm'] as Map)
        : <String, dynamic>{};
    return InstallCheck(
      unresponsive: (json['unresponsive'] as num?)?.toInt() ?? 0,
      unassigned: (json['unassigned'] as num?)?.toInt() ?? 0,
      micsUnassigned: (json['mics_unassigned'] as num?)?.toInt() ?? 0,
      activeLoops: (json['active_loops'] as num?)?.toInt() ?? 0,
      freshBackup: json['fresh_backup'] == true,
      backupVerified: json['backup_verified'] == true,
      automaticBackups: json['automatic_backups'] == true,
      alarmConfigured: alarm['configured'] == true,
      alarmMessage: alarm['message']?.toString() ?? 'No configurada todavía',
    );
  }
}

class InstallSession {
  const InstallSession({
    required this.id,
    required this.baseUrl,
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
    this.updatedAt,
  });

  final String id;
  final String baseUrl;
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
    DateTime? updatedAt,
  }) =>
      InstallSession(
        id: id,
        baseUrl: baseUrl,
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
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toProgressDocument() => {
        'id': id,
        'base_url': baseUrl,
        'step': step.name,
        'completed': completed.map((value) => value.name).toList(),
        'pending': pending.map((value) => value.name).toList(),
        'home_name': homeName,
        'country': country,
        'language': language,
        'kind': kind.name,
        'location': location,
        'rooms': rooms.map((value) => value.toJson()).toList(),
      };

  /// Local persistence uses the same top-level shape returned by server status.
  Map<String, dynamic> toJson() => {
        ...toProgressDocument(),
        'revision': revision,
        if (updatedAt != null)
          'updated_at': updatedAt!.millisecondsSinceEpoch / 1000,
      };

  factory InstallSession.fromJson(Map<String, dynamic> json) {
    T enumValue<T extends Enum>(List<T> values, dynamic raw, T fallback) =>
        values.where((value) => value.name == raw).firstOrNull ?? fallback;
    Set<InstallStep> steps(dynamic raw) => (raw as List? ?? const [])
        .map((value) =>
            enumValue(InstallStep.values, value, InstallStep.connect))
        .toSet();

    return InstallSession(
      id: json['id']?.toString() ?? '',
      baseUrl: json['base_url']?.toString() ?? '',
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      step: enumValue(InstallStep.values, json['step'], InstallStep.connect),
      completed: steps(json['completed']),
      pending: steps(json['pending']),
      homeName: json['home_name']?.toString() ?? '',
      country: json['country']?.toString() ?? 'ES',
      language: json['language']?.toString() ?? 'es',
      kind: enumValue(HomeKind.values, json['kind'], HomeKind.apartment),
      location: json['location']?.toString() ?? '',
      rooms: (json['rooms'] as List? ?? const [])
          .whereType<Map>()
          .map(
              (value) => InstallRoom.fromJson(Map<String, dynamic>.from(value)))
          .toList(),
      updatedAt: _serverTime(json['updated_at']),
    );
  }
}

DateTime? _serverTime(dynamic value) {
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch((value * 1000).round(),
        isUtc: true);
  }
  return DateTime.tryParse(value?.toString() ?? '')?.toUtc();
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
