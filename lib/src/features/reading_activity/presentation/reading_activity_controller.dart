import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../constants/db_keys.dart';
import '../../../global_providers/global_providers.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import '../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../data/reading_activity_repository.dart';
import '../domain/reading_activity_model.dart';

class ReadingActivityAutoCloseDaysNotifier extends Notifier<int> {
  @override
  int build() =>
      ref
          .watch(sharedPreferencesProvider)
          .getInt(DBKeys.readingActivityAutoCloseDays.name) ??
      (DBKeys.readingActivityAutoCloseDays.initial as int);

  Future<void> setDays(int days) async {
    final clamped = days.clamp(1, 30);
    await ref
        .read(sharedPreferencesProvider)
        .setInt(DBKeys.readingActivityAutoCloseDays.name, clamped);
    state = clamped;
  }
}

final readingActivityAutoCloseDaysProvider =
    NotifierProvider<ReadingActivityAutoCloseDaysNotifier, int>(
      ReadingActivityAutoCloseDaysNotifier.new,
    );

class ReadingActivityUpdatePromptEnabledNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref
          .watch(sharedPreferencesProvider)
          .getBool(DBKeys.readingActivityUpdatePromptEnabled.name) ??
      (DBKeys.readingActivityUpdatePromptEnabled.initial as bool);

  Future<void> setEnabled(bool enabled) async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(DBKeys.readingActivityUpdatePromptEnabled.name, enabled);
    state = enabled;
  }
}

final readingActivityUpdatePromptEnabledProvider =
    NotifierProvider<ReadingActivityUpdatePromptEnabledNotifier, bool>(
      ReadingActivityUpdatePromptEnabledNotifier.new,
    );

class ReadingActivityController extends AsyncNotifier<ReadingActivityState> {
  ReadingActivityController(this.mangaId);
  final int mangaId;

  @override
  Future<ReadingActivityState> build() async {
    final manga = await ref.watch(mangaWithIdProvider(mangaId: mangaId).future);
    final metas = <String, String>{
      for (final m in manga?.meta ?? const []) m.key: m.value,
    };
    final repo = ref.read(readingActivityRepositoryProvider);
    final loaded = await repo.loadFromMetas(metas);
    final timeoutDays = ref.watch(readingActivityAutoCloseDaysProvider);
    final evaluated = loaded.applyInactivityAutoClose(timeoutDays: timeoutDays);
    if (!identical(evaluated, loaded)) {
      await repo.saveState(mangaId, evaluated, metas);
    }
    return evaluated;
  }

  Future<Map<String, String>> _currentMetas() async {
    final manga = ref.read(mangaWithIdProvider(mangaId: mangaId)).value;
    return <String, String>{
      for (final m in manga?.meta ?? const []) m.key: m.value,
    };
  }

  Future<void> _commit(
    ReadingActivityState next, {
    bool bestEffort = false,
  }) async {
    state = AsyncData(next);
    try {
      final metas = await _currentMetas();
      await ref
          .read(readingActivityRepositoryProvider)
          .saveState(mangaId, next, metas);
      if (ref.mounted && !bestEffort) {
        ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
      }
    } catch (_) {
      if (!bestEffort) rethrow;
    }
  }

  int _nextSessionId(ReadingActivityState cur) => cur.sessions.isEmpty
      ? 1
      : cur.sessions.map((s) => s.id).reduce((a, b) => a > b ? a : b) + 1;

  Future<ReadingSession> startNewSession({
    required ReadingSessionType type,
    required double startChapterNumber,
    required double targetEndChapterNumber,
    String? note,
  }) async {
    final cur = state.value ?? const ReadingActivityState();
    final now = DateTime.now().millisecondsSinceEpoch;
    final updatedSessions = cur.sessions.map((s) {
      if (s.status == ReadingSessionStatus.closed || s.isActive) {
        return s.copyWith(
          status: ReadingSessionStatus.completed,
          autoClosed: false,
        );
      }
      return s;
    }).toList();

    final created = ReadingSession(
      id: _nextSessionId(cur),
      type: type,
      status: ReadingSessionStatus.active,
      autoClosed: false,
      startDateMs: now,
      endDateMs: now,
      lastActivityAtMs: now,
      startChapterNumber: startChapterNumber,
      endChapterNumber: startChapterNumber,
      targetEndChapterNumber: targetEndChapterNumber,
      note: note,
    );

    await _commit(
      cur.copyWith(
        sessions: [...updatedSessions, created],
        updatedAtMs: now,
      ),
    );
    return created;
  }

  Future<void> resumeSession(
    int sessionId, {
    double? extendTargetChapterNumber,
  }) async {
    final cur = state.value ?? const ReadingActivityState();
    final now = DateTime.now().millisecondsSinceEpoch;
    final updated = cur.sessions.map((s) {
      if (s.id == sessionId) {
        final target = extendTargetChapterNumber != null &&
                extendTargetChapterNumber > s.targetEndChapterNumber
            ? extendTargetChapterNumber
            : s.targetEndChapterNumber;
        return s.copyWith(
          status: ReadingSessionStatus.active,
          autoClosed: false,
          lastActivityAtMs: now,
          targetEndChapterNumber: target,
          note: 'Resumed — new reads extend this session',
        );
      }
      if (s.isActive) {
        return s.copyWith(
          status: ReadingSessionStatus.closed,
          autoClosed: false,
          endDateMs: now,
          note: 'Paused when Session #$sessionId was resumed',
        );
      }
      return s;
    }).toList();

    await _commit(cur.copyWith(sessions: updated, updatedAtMs: now));
  }

  Future<void> completeSession(int sessionId) async {
    final cur = state.value ?? const ReadingActivityState();
    final now = DateTime.now().millisecondsSinceEpoch;
    var rereadCount = cur.rereadCount;
    final updated = cur.sessions.map((s) {
      if (s.id != sessionId) return s;
      if (s.type == ReadingSessionType.reread &&
          s.endChapterNumber >= s.targetEndChapterNumber) {
        rereadCount += 1;
      }
      return s.copyWith(
        status: ReadingSessionStatus.completed,
        autoClosed: false,
        endDateMs: now,
      );
    }).toList();

    await _commit(
      cur.copyWith(
        rereadCount: rereadCount,
        sessions: updated,
        updatedAtMs: now,
      ),
    );
  }

  Future<void> deleteSession(
    int sessionId, {
    bool alsoRemoveFromHistory = false,
  }) async {
    final cur = state.value ?? const ReadingActivityState();
    final now = DateTime.now().millisecondsSinceEpoch;
    final updated = cur.sessions.where((s) => s.id != sessionId).toList();
    await _commit(cur.copyWith(sessions: updated, updatedAtMs: now));
    if (alsoRemoveFromHistory) {
      await ref
          .read(readingActivityRepositoryProvider)
          .hideSeriesFromHistory(mangaId, clearedAtMs: now);
    }
  }

  Future<void> clearAll({bool alsoRemoveFromHistory = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _commit(
      ReadingActivityState(
        rereadCount: 0,
        highestReadChapterNumber: 0,
        sessions: const [],
        updatedAtMs: now,
      ),
    );
    if (alsoRemoveFromHistory) {
      await ref
          .read(readingActivityRepositoryProvider)
          .hideSeriesFromHistory(mangaId, clearedAtMs: now);
    }
  }

  Future<void> recordChapterRead({
    required double chapterNumber,
    required double targetEndChapterNumber,
  }) async {
    final cur = state.value ?? const ReadingActivityState();
    final now = DateTime.now().millisecondsSinceEpoch;
    final highest = chapterNumber > cur.highestReadChapterNumber
        ? chapterNumber
        : cur.highestReadChapterNumber;

    final active = cur.activeSession;
    if (active == null) {
      final created = ReadingSession(
        id: _nextSessionId(cur),
        type: ReadingSessionType.initial,
        status: ReadingSessionStatus.active,
        autoClosed: false,
        startDateMs: now,
        endDateMs: now,
        lastActivityAtMs: now,
        startChapterNumber: chapterNumber,
        endChapterNumber: chapterNumber,
        targetEndChapterNumber: targetEndChapterNumber,
      );
      await _commit(
        cur.copyWith(
          highestReadChapterNumber: highest,
          sessions: [...cur.sessions, created],
          updatedAtMs: now,
        ),
        bestEffort: true,
      );
      return;
    }

    var rereadCount = cur.rereadCount;
    final newEnd = chapterNumber > active.endChapterNumber
        ? chapterNumber
        : active.endChapterNumber;
    final finishedReread =
        active.type == ReadingSessionType.reread &&
        newEnd >= active.targetEndChapterNumber;
    if (finishedReread) {
      rereadCount += 1;
    }

    final updated = cur.sessions.map((s) {
      if (s.id != active.id) return s;
      return s.copyWith(
        endDateMs: now,
        lastActivityAtMs: now,
        endChapterNumber: newEnd,
        status: finishedReread ? ReadingSessionStatus.completed : s.status,
      );
    }).toList();

    await _commit(
      cur.copyWith(
        rereadCount: rereadCount,
        highestReadChapterNumber: highest,
        sessions: updated,
        updatedAtMs: now,
      ),
      bestEffort: true,
    );
  }

  /// Counts genuinely new chapter numbers beyond the last closed session's endChapterNumber
  /// so duplicate scanlators do not false-trigger the update prompt.
  static List<ChapterDto> newChaptersSinceLastClosed(
    ReadingActivityState activity,
    List<ChapterDto> chapters,
  ) {
    final last = activity.latestSession;
    if (last == null || last.isActive) return const [];
    final seenNumbers = <double>{};
    final newer = <ChapterDto>[];
    for (final ch in chapters) {
      final numVal = ch.chapterNumber;
      if (numVal > last.endChapterNumber && seenNumbers.add(numVal)) {
        newer.add(ch);
      }
    }
    return newer;
  }
}

final readingActivityProvider = AsyncNotifierProvider.family<
  ReadingActivityController,
  ReadingActivityState,
  int
>(ReadingActivityController.new);
