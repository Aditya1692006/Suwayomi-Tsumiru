# Build, Analyzer & Test Error Log (`Suwayomi-Tsumiru`)

Tracking every failure encountered while building and testing the **Reading Activity** + **History Delete** features on GitHub Actions, along with root causes and verified fixes.

---

## Error 1 — GitHub OAuth `workflow` scope rejection
- **Where:** `git push -u origin feat/reading-activity`
- **Error:**
  `refusing to allow an OAuth App to create or update workflow .github/workflows/windows-check.yml without workflow scope`
- **Root Cause:** `gh auth login` OAuth token does not request the `workflow` scope by default, so pushes modifying `.github/workflows/*.yml` are rejected.
- **Fix:** Reverted `.github/workflows/windows-check.yml` and used the existing `release-fork.yml` (`workflow_dispatch` / tag release) instead.

---

## Error 2 — Riverpod 3 `FamilyAsyncNotifier` removed (31 analyzer errors)
- **Where:** `lib/src/features/reading_activity/presentation/reading_activity_controller.dart` (Run `53097526447` / `verify`)
- **Error:**
  `Undefined name 'ref'`, `Undefined name 'arg'`, `Undefined name 'state'`, `'ReadingActivityController' doesn't conform to the bound 'AsyncNotifier<ReadingActivityState>'`
- **Root Cause:** The repository uses **Riverpod 3.x**, where `FamilyAsyncNotifier` was removed. Family notifiers now extend `AsyncNotifier<T>` directly and receive the family parameter in the constructor (`ReadingActivityController(this.mangaId); final int mangaId;`).
- **Fix:** Migrated `ReadingActivityController` to `extends AsyncNotifier<ReadingActivityState>` with `ReadingActivityController(this.mangaId); final int mangaId;` (commit `43a8ad2`).

---

## Error 3 — Missing `offlineReadDatabaseProvider` import & minor lints (10 analyzer issues)
- **Where:** Run `53098358491` (`verify`)
- **Errors:**
  1. `Undefined class 'OfflineDatabase'` and `Undefined name 'offlineDatabaseProvider'` / `offlineReadDatabaseProvider` in `reading_activity_repository.dart`.
  2. `Map<dynamic, dynamic>` cannot be assigned to `Map<String, String>` in `reading_activity_controller.dart` (untyped `const []` fallback).
  3. Dead null-aware expression & unnecessary interpolation on non-nullable `chapter.user.lastReadAt` in `history_repository.dart`.
  4. `directives_ordering` and `duplicate_import` in `series_header.dart` and `reader_wrapper.dart`.
- **Fix:** Imported `offline_database.dart` and `offline_repository.dart` (which provides `offlineReadDatabaseProvider`), typed map literals as `<String, String>{...}`, simplified `int.tryParse(chapter.user.lastReadAt)`, and sorted/deduplicated imports (commit `62a1223`, `cd4c74e`). Result: **`flutter analyze` passed with 0 issues.**

---

## Error 4 — 9 Widget Tests Failing on `OperationMessageException` from `ReaderWrapper`
- **Where:** Run `53115306921` (`verify` / `flutter test`: 452 passed, 9 failed)
  - `test/src/widgets/shell/desktop_window_scaffold_test.dart`: `routes outside the shells keep the strip`
  - `test/src/features/manga_book/reader/reader_screen_test.dart` (8 reader tests)
- **Error:**
  `OperationMessageException: Server returned a non-JSON response (HTTP 400)` escaping `ReaderWrapper.build` → `ReadingActivityController.recordChapterRead` → `_commit` → `ReadingActivityRepository.saveState` → `WebUiMetaRepository.writeMangaValue`.
- **Root Cause:** Under `TestWidgetsFlutterBinding`, unmocked HTTP/GraphQL requests return HTTP 400. Firing `recordChapterRead` as an unguarded `Future.microtask` inside `ReaderWrapper.build` threw an unhandled async exception in widget tests that mount `ReaderWrapper` without stubbing `GetWebUiMangaMetas` / `SetWebUiMangaMetas`, and invalidated `mangaWithIdProvider` mid-test.
- **Fix:** Make `recordChapterRead` best-effort (`bestEffort: true` in `_commit`), catching network/GraphQL errors gracefully and skipping `ref.invalidate(mangaWithIdProvider)` when persistence fails (or in `ReaderWrapper`), so background activity logging never crashes the reader or tests.

---

## Error 5 — `Package Windows` `Compress-Archive` path failure on branch with `/`
- **Where:** Run `53115303433` (`Build windows` → `Package Windows`)
- **Error:**
  `The path 'D:\a\Suwayomi-Tsumiru\Suwayomi-Tsumiru\dist\tsumiru-feat' either does not exist or is not a valid file system path.`
- **Root Cause:** `release-fork.yml` names the archive `dist\${env:pkg_name}-${ref_name}-windows-x64.zip`. Because the branch name `feat/reading-activity` contained `/`, PowerShell treated `tsumiru-feat` as a non-existent directory. Also, `Attach to the draft release` only runs on `refs/tags/v*.*.*`.
- **Fix:** Use a slash-free branch name (`reading-activity`) and/or tag a release matching `pubspec.yaml` (`v...`) on a draft GitHub Release so `Package Windows` zips cleanly and attaches the Windows bundle to the release.

---

## Error 6 — `reader_chapter_sheet_test.dart` l10n & enum persistence mismatches
- **Where:** Run `53139867548` (`verify` → `flutter test`: 462 passed, 2 failed)
- **Errors:**
  1. `Page 5` not found: `app_en.arb` formats `page(number)` as `"Page: {number}"` (with colon).
  2. `type 'String' is not a subtype of type 'int?' in type cast` in `MangaChapterDisplayMode.build`: `SharedPreferenceEnumClientMixin` stores enum `.index` (`int`), not `.name` (`String`).
- **Fix:** Updated assertions to `'Page: 5'` / `'Page: 10'`, seeded `DBKeys.chapterDisplay.name` with `ChapterDisplay.chapterNumber.index`, and overrode `downloadAheadLimitProvider` to `0` in tests.
