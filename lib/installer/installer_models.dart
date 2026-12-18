enum InstallStep { connect, home, rooms, devices, voice, check, handover }

enum HomeKind { apartment, house, villa }

enum InstallBlocker {
  unavailableDevices,
  unassignedDevices,
  unassignedMicrophones,
  activeLoops,
  freshBackup
}

class BoxQrPayload {
  const BoxQrPayload(
      {required this.baseUrl, required this.boxId, required this.claimCode});
  final Uri baseUrl;
  final String boxId;
  final String claimCode;
}

class InstallRoom {
  const InstallRoom(
      {required this.name, this.aliases = const [], this.applied = false});
  final String name;
  final List<String> aliases;
  final bool applied;

  Map<String, dynamic> toJson() =>
      {'name': name, 'aliases': aliases, 'applied': applied};
  factory InstallRoom.fromJson(Map<String, dynamic> json) => InstallRoom(
        name: json['name']?.toString() ?? '',
        aliases: (json['aliases'] as List? ?? const [])
            .map((e) => e.toString())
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

  InstallDevice copyWith(
          {String? name,
          String? room,
          List<String>? aliases,
          String? kind,
          bool? applied}) =>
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
            .map((e) => e.toString())
            .toList(),
        available: json['available'] != false,
        kind: json['kind']?.toString(),
        applied: json['applied'] == true,
      );
}

class InstallCheck {
  const InstallCheck({
    this.unavailableDevices = 0,
    this.unassignedDevices = 0,
    this.unassignedMicrophones = 0,
    this.activeLoops = 0,
    this.freshBackup = false,
    this.alarmTested = false,
    this.automaticBackups = false,
  });
  final int unavailableDevices;
  final int unassignedDevices;
  final int unassignedMicrophones;
  final int activeLoops;
  final bool freshBackup;
  final bool alarmTested;
  final bool automaticBackups;

  /// Exactly five delivery blockers. Alarm is deliberately informational in Phase 1.
  Set<InstallBlocker> get blockers => {
        if (unavailableDevices > 0) InstallBlocker.unavailableDevices,
        if (unassignedDevices > 0) InstallBlocker.unassignedDevices,
        if (unassignedMicrophones > 0) InstallBlocker.unassignedMicrophones,
        if (activeLoops > 0) InstallBlocker.activeLoops,
        if (!freshBackup || !automaticBackups) InstallBlocker.freshBackup,
      };
  bool get canHandover => blockers.isEmpty;

  factory InstallCheck.fromJson(Map<String, dynamic> json) => InstallCheck(
        unavailableDevices: (json['unavailable_devices'] as num?)?.toInt() ?? 0,
        unassignedDevices: (json['unassigned_devices'] as num?)?.toInt() ?? 0,
        unassignedMicrophones:
            (json['unassigned_microphones'] as num?)?.toInt() ?? 0,
        activeLoops: (json['active_loops'] as num?)?.toInt() ?? 0,
        freshBackup: json['fresh_backup'] == true,
        alarmTested: json['alarm_tested'] == true,
        automaticBackups: json['automatic_backups'] == true,
      );
}

class InstallSession {
  const InstallSession({
    required this.id,
    required this.baseUrl,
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

  InstallSession copyWith(
          {InstallStep? step,
          Set<InstallStep>? completed,
          Set<InstallStep>? pending,
          String? homeName,
          String? country,
          String? language,
          HomeKind? kind,
          String? location,
          List<InstallRoom>? rooms,
          DateTime? updatedAt}) =>
      InstallSession(
        id: id,
        baseUrl: baseUrl,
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

  Map<String, dynamic> toJson() => {
        'id': id,
        'base_url': baseUrl,
        'step': step.name,
        'completed': completed.map((e) => e.name).toList(),
        'pending': pending.map((e) => e.name).toList(),
        'home_name': homeName,
        'country': country,
        'language': language,
        'kind': kind.name,
        'location': location,
        'rooms': rooms.map((e) => e.toJson()).toList(),
        'updated_at': (updatedAt ?? DateTime.now().toUtc()).toIso8601String(),
      };

  factory InstallSession.fromJson(Map<String, dynamic> json) {
    T enumValue<T extends Enum>(List<T> values, dynamic raw, T fallback) =>
        values.where((e) => e.name == raw).firstOrNull ?? fallback;
    Set<InstallStep> steps(dynamic raw) => (raw as List? ?? const [])
        .map((e) => enumValue(InstallStep.values, e, InstallStep.connect))
        .toSet();
    return InstallSession(
      id: json['id']?.toString() ?? '',
      baseUrl: json['base_url']?.toString() ?? '',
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
          .map((e) => InstallRoom.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? ''),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
