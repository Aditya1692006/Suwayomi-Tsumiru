// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/constants/db_keys.dart';
import 'package:tsumiru/src/constants/enum.dart';
import 'package:tsumiru/src/features/auth/data/auth_credentials_store.dart';
import 'package:tsumiru/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:tsumiru/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:tsumiru/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:tsumiru/src/features/manga_book/domain/downloads/downloads_model.dart';
import 'package:tsumiru/src/features/manga_book/presentation/downloads/controller/downloads_controller.dart';
import 'package:tsumiru/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:tsumiru/src/features/manga_book/presentation/reader/widgets/chrome/reader_bottom_controls.dart';
import 'package:tsumiru/src/features/offline/data/offline_repository.dart';
import 'package:tsumiru/src/global_providers/global_providers.dart';
import 'package:tsumiru/src/l10n/generated/app_localizations.dart';
import 'package:tsumiru/src/utils/theme/brand.dart';
import 'package:tsumiru/src/utils/webui_meta/webui_settings.dart';

ChapterDto _chapter({
  required int id,
  required String name,
  bool isRead = false,
  bool isDownloaded = false,
  bool isBookmarked = false,
  int lastPageRead = 0,
  String? scanlator = 'Group A',
}) => ChapterDto(
  chapterNumber: id.toDouble(),
  fetchedAt: '0',
  id: id,
  mangaId: 1,
  name: name,
  pageCount: 20,
  scanlator: scanlator,
  sourceOrder: id,
  uploadDate: '0',
  url: '',
  meta: const [],
  user: Fragment$ChapterDto$user(
    isBookmarked: isBookmarked,
    isDownloaded: isDownloaded,
    isRead: isRead,
    lastPageRead: lastPageRead,
    lastReadAt: isRead ? '1' : '0',
  ),
);

class _FakeSession extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}

class _CountingChapters extends MangaChapterList {
  _CountingChapters(this.chapters);
  final List<ChapterDto> chapters;
  int refreshCalls = 0;

  @override
  Future<List<ChapterDto>?> build({required int mangaId}) async => chapters;

  @override
  Future<void> refresh([bool onlineFetch = false]) async {
    refreshCalls++;
  }
}

class _FakeRepo extends MangaBookRepository {
  _FakeRepo()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );
}

void main() {
  testWidgets(
    'ReaderChapterSheet matches entry read/completed/downloaded styling and refreshes on mount',
    (tester) async {
      SharedPreferences.setMockInitialValues(const {});
      final prefs = await SharedPreferences.getInstance();
      final chaptersNotifier = _CountingChapters([
        _chapter(
          id: 1,
          name: 'Prologue Read',
          isRead: true,
          isDownloaded: true,
          lastPageRead: 9,
        ),
        _chapter(
          id: 2,
          name: 'In Progress Downloaded',
          isRead: false,
          isDownloaded: true,
          isBookmarked: true,
          lastPageRead: 4,
        ),
        _chapter(
          id: 3,
          name: 'Unread Not Downloaded',
          isRead: false,
          isDownloaded: false,
          lastPageRead: 0,
        ),
      ]);
      final updatesController = StreamController<DownloadUpdatesDto?>.broadcast();
      addTearDown(updatesController.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authCredentialsStoreProvider.overrideWith(_FakeSession.new),
            mangaBookRepositoryProvider.overrideWithValue(_FakeRepo()),
            offlineReadDatabaseProvider.overrideWithValue(null),
            offlineSyncProvider.overrideWithValue(null),
            mangaChapterListProvider(
              mangaId: 1,
            ).overrideWith(() => chaptersNotifier),
            downloadUpdatesProvider.overrideWith(
              (ref) => updatesController.stream,
            ),
            downloadStatusProvider.overrideWith((ref) async => null),
            downloadAheadLimitProvider.overrideWithValue(0),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: ReaderChapterSheet(
                  chapters: chaptersNotifier.chapters,
                  currentChapterId: 2,
                  mangaId: 1,
                  readerContext: context,
                  scrollController: ScrollController(),
                  transVertical: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Refreshes chapter list cleanly on sheet mount.
      expect(chaptersNotifier.refreshCalls, 1);

      // Completed chapter dims title & hides Page N even when lastPageRead > 0.
      final readTitle = tester.widget<Text>(find.text('Prologue Read'));
      final context = tester.element(find.text('Prologue Read'));
      expect(readTitle.style?.color, readDimColor(context));
      expect(find.textContaining('Page: 10'), findsNothing);

      // In-progress chapter keeps bright styling and shows Page: 5.
      final activeTitle = tester.widget<Text>(
        find.text('In Progress Downloaded'),
      );
      expect(activeTitle.style?.color, isNull);
      expect(find.textContaining('Page: 5'), findsOneWidget);

      // Bookmark & downloaded icons match entry row cleanly without overflow.
      expect(find.byIcon(FluentIcons.bookmark_24_filled), findsOneWidget);
      expect(find.byIcon(FluentIcons.cloud_checkmark_24_filled), findsNWidgets(2));
      expect(find.byIcon(FluentIcons.cloud_arrow_down_24_regular), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ReaderChapterSheet respects ChapterDisplay.chapterNumber', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      DBKeys.chapterDisplay.name: ChapterDisplay.chapterNumber.index,
    });
    final prefs = await SharedPreferences.getInstance();
    final chaptersNotifier = _CountingChapters([
      _chapter(id: 7, name: 'Custom Title'),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authCredentialsStoreProvider.overrideWith(_FakeSession.new),
          mangaBookRepositoryProvider.overrideWithValue(_FakeRepo()),
          offlineReadDatabaseProvider.overrideWithValue(null),
          offlineSyncProvider.overrideWithValue(null),
          mangaChapterListProvider(
            mangaId: 1,
          ).overrideWith(() => chaptersNotifier),
          downloadUpdatesProvider.overrideWith((ref) => const Stream.empty()),
          downloadStatusProvider.overrideWith((ref) async => null),
          downloadAheadLimitProvider.overrideWithValue(0),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: ReaderChapterSheet(
                chapters: chaptersNotifier.chapters,
                currentChapterId: 7,
                mangaId: 1,
                readerContext: context,
                scrollController: ScrollController(),
                transVertical: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chapter 7'), findsOneWidget);
    expect(find.text('Custom Title'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ReaderChapterSheet hides DownloadStatusIcon on local source', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final chaptersNotifier = _CountingChapters([
      _chapter(id: 1, name: 'Local One'),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authCredentialsStoreProvider.overrideWith(_FakeSession.new),
          mangaBookRepositoryProvider.overrideWithValue(_FakeRepo()),
          offlineReadDatabaseProvider.overrideWithValue(null),
          offlineSyncProvider.overrideWithValue(null),
          mangaChapterListProvider(
            mangaId: 1,
          ).overrideWith(() => chaptersNotifier),
          downloadUpdatesProvider.overrideWith((ref) => const Stream.empty()),
          downloadStatusProvider.overrideWith((ref) async => null),
          downloadAheadLimitProvider.overrideWithValue(0),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: ReaderChapterSheet(
                chapters: chaptersNotifier.chapters,
                currentChapterId: 1,
                mangaId: 1,
                isLocalSource: true,
                readerContext: context,
                scrollController: ScrollController(),
                transVertical: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(FluentIcons.cloud_arrow_down_24_regular), findsNothing);
    expect(find.byIcon(FluentIcons.cloud_checkmark_24_filled), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
