import 'dart:convert';

enum ReadingSessionType {
  initial,
  continuation,
  reread;

  static ReadingSessionType fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw,
    orElse: () => ReadingSessionType.initial,
  );
}

enum ReadingSessionStatus {
  active,
  closed,
  completed,
  abandoned;

  static ReadingSessionStatus fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw,
    orElse: () => ReadingSessionStatus.closed,
  );
}

class ReadingSession {
  const ReadingSession({
    required this.id,
    required this.type,
    required this.status,
    required this.autoClosed,
    required this.startDateMs,
    required this.endDateMs,
    required this.lastActivityAtMs,
    required this.startChapterNumber,
    required this.endChapterNumber,
    required this.targetEndChapterNumber,
    this.note,
  });

  final int id;
  final ReadingSessionType type;
  final ReadingSessionStatus status;
  final bool autoClosed;
  final int startDateMs;
  final int endDateMs;
  final int lastActivityAtMs;
  final double startChapterNumber;
  final double endChapterNumber;
  final double targetEndChapterNumber;
  final String? note;

  bool get isActive => status == ReadingSessionStatus.active;

  ReadingSession copyWith({
    int? id,
    ReadingSessionType? type,
    ReadingSessionStatus? status,
    bool? autoClosed,
    int? startDateMs,
    int? endDateMs,
    int? lastActivityAtMs,
    double? startChapterNumber,
    double? endChapterNumber,
    double? targetEndChapterNumber,
    String? note,
  }) => ReadingSession(
    id: id ?? this.id,
    type: type ?? this.type,
    status: status ?? this.status,
    autoClosed: autoClosed ?? this.autoClosed,
    startDateMs: startDateMs ?? this.startDateMs,
    endDateMs: endDateMs ?? this.endDateMs,
    lastActivityAtMs: lastActivityAtMs ?? this.lastActivityAtMs,
    startChapterNumber: startChapterNumber ?? this.startChapterNumber,
    endChapterNumber: endChapterNumber ?? this.endChapterNumber,
    targetEndChapterNumber:
        targetEndChapterNumber ?? this.targetEndChapterNumber,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'status': status.name,
    'autoClosed': autoClosed,
    'startDateMs': startDateMs,
    'endDateMs': endDateMs,
    'lastActivityAtMs': lastActivityAtMs,
    'startChapterNumber': startChapterNumber,
    'endChapterNumber': endChapterNumber,
    'targetEndChapterNumber': targetEndChapterNumber,
    if (note != null) 'note': note,
  };

  factory ReadingSession.fromJson(Map<String, dynamic> json) => ReadingSession(
    id: (json['id'] as num?)?.toInt() ?? 1,
    type: ReadingSessionType.fromName(json['type'] as String?),
    status: ReadingSessionStatus.fromName(json['status'] as String?),
    autoClosed: json['autoClosed'] as bool? ?? false,
    startDateMs: (json['startDateMs'] as num?)?.toInt() ?? 0,
    endDateMs: (json['endDateMs'] as num?)?.toInt() ?? 0,
    lastActivityAtMs: (json['lastActivityAtMs'] as num?)?.toInt() ?? 0,
    startChapterNumber: (json['startChapterNumber'] as num?)?.toDouble() ?? 1,
    endChapterNumber: (json['endChapterNumber'] as num?)?.toDouble() ?? 1,
    targetEndChapterNumber:
        (json['targetEndChapterNumber'] as num?)?.toDouble() ?? 1,
    note: json['note'] as String?,
  );
}

class ReadingActivityState {
  const ReadingActivityState({
    this.rereadCount = 0,
    this.highestReadChapterNumber = 0,
    this.sessions = const [],
    this.updatedAtMs = 0,
  });

  static const int maxStoredClosedSessions = 20;

  final int rereadCount;
  final double highestReadChapterNumber;
  final List<ReadingSession> sessions;
  final int updatedAtMs;

  ReadingSession? get activeSession {
    for (var i = sessions.length - 1; i >= 0; i--) {
      if (sessions[i].isActive) return sessions[i];
    }
    return null;
  }

  ReadingSession? get latestSession =>
      sessions.isEmpty ? null : sessions.last;

  int? get firstReadDateMs =>
      sessions.isEmpty ? null : sessions.first.startDateMs;

  /// Lazily auto-closes any active session whose inactivity exceeds [timeoutDays].
  ReadingActivityState applyInactivityAutoClose({
    required int timeoutDays,
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final cutoffMs = Duration(days: timeoutDays).inMilliseconds;
    var changed = false;
    final updated = sessions.map((s) {
      if (s.isActive && (now - s.lastActivityAtMs) > cutoffMs) {
        changed = true;
        return s.copyWith(
          status: ReadingSessionStatus.closed,
          autoClosed: true,
          note: 'Auto-closed after $timeoutDays days of inactivity',
        );
      }
      return s;
    }).toList();
    if (!changed) return this;
    return copyWith(sessions: updated, updatedAtMs: now);
  }

  ReadingActivityState copyWith({
    int? rereadCount,
    double? highestReadChapterNumber,
    List<ReadingSession>? sessions,
    int? updatedAtMs,
  }) {
    final rawSessions = sessions ?? this.sessions;
    final capped = _capClosedSessions(rawSessions);
    return ReadingActivityState(
      rereadCount: rereadCount ?? this.rereadCount,
      highestReadChapterNumber:
          highestReadChapterNumber ?? this.highestReadChapterNumber,
      sessions: capped,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  static List<ReadingSession> _capClosedSessions(List<ReadingSession> input) {
    final nonActive = input.where((s) => !s.isActive).toList();
    if (nonActive.length <= maxStoredClosedSessions) return input;
    final dropCount = nonActive.length - maxStoredClosedSessions;
    final toDrop = nonActive.take(dropCount).map((s) => s.id).toSet();
    return input.where((s) => !toDrop.contains(s.id)).toList();
  }

  String encode() => jsonEncode({
    'rereadCount': rereadCount,
    'highestReadChapterNumber': highestReadChapterNumber,
    'updatedAtMs': updatedAtMs,
    'sessions': sessions.map((s) => s.toJson()).toList(),
  });

  factory ReadingActivityState.decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const ReadingActivityState();
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final rawSessions = (map['sessions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ReadingSession.fromJson)
          .toList();
      return ReadingActivityState(
        rereadCount: (map['rereadCount'] as num?)?.toInt() ?? 0,
        highestReadChapterNumber:
            (map['highestReadChapterNumber'] as num?)?.toDouble() ?? 0,
        updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
        sessions: rawSessions,
      );
    } catch (_) {
      return const ReadingActivityState();
    }
  }
}
