import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../constants/db_keys.dart';
import '../../../global_providers/global_providers.dart';
import '../../../utils/webui_meta/webui_meta_codec.dart';
import '../../../utils/webui_meta/webui_meta_repository.dart';
import '../../offline/data/offline_database.dart';
import '../../offline/data/offline_download_providers.dart';
import '../domain/reading_activity_model.dart';

const String kReadingActivityMetaKey = 'readingActivity';

class ReadingActivityRepository {
  const ReadingActivityRepository(
    this.client,
    this.prefs, {
    required this.readOfflineDb,
  });

  final GraphQLClient client;
  final SharedPreferences prefs;
  final OfflineDatabase? Function() readOfflineDb;

  Future<ReadingActivityState> loadFromMetas(
    Map<String, String> existingMetas,
  ) async {
    final raw = readWebUiValue(existingMetas, kReadingActivityMetaKey);
    return ReadingActivityState.decode(raw);
  }

  Future<void> saveState(
    int mangaId,
    ReadingActivityState state,
    Map<String, String> existingMetas,
  ) async {
    final repo = WebUiMetaRepository(client, readOfflineDb: readOfflineDb);
    final payload = state.sessions.isEmpty && state.rereadCount == 0
        ? null
        : state.encode();
    await repo.writeMangaValue(
      mangaId,
      kReadingActivityMetaKey,
      payload,
      existingMetas,
    );
  }

  /// Stores `{mangaId: clearedAtMs}` entries so History rows can be hidden
  /// without mutating server chapter read state or Reading Activity.
  Map<int, int> getHiddenHistoryMap() {
    final raw =
        prefs.getStringList(DBKeys.hiddenHistoryEntries.name) ?? const [];
    final map = <int, int>{};
    for (final entry in raw) {
      final parts = entry.split(':');
      if (parts.length != 2) continue;
      final mangaId = int.tryParse(parts[0]);
      final ts = int.tryParse(parts[1]);
      if (mangaId != null && ts != null) {
        map[mangaId] = ts;
      }
    }
    return map;
  }

  Future<void> hideSeriesFromHistory(int mangaId, {int? clearedAtMs}) async {
    final map = getHiddenHistoryMap();
    map[mangaId] = clearedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    final encoded = map.entries.map((e) => '${e.key}:${e.value}').toList();
    await prefs.setStringList(DBKeys.hiddenHistoryEntries.name, encoded);
  }
}

final readingActivityRepositoryProvider = Provider<ReadingActivityRepository>(
  (ref) => ReadingActivityRepository(
    ref.watch(graphQlClientProvider),
    ref.watch(sharedPreferencesProvider),
    readOfflineDb: () => ref.read(offlineReadDatabaseProvider),
  ),
);
