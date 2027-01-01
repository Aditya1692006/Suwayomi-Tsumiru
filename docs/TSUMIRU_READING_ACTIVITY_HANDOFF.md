# Suwayomi-Tsumiru — Reading Activity & History Delete Handoff

## 1. Upstream Repository
- **GitHub:** `https://github.com/Suwayomi/Suwayomi-Tsumiru`
- **Local Workspace (with implemented changes & UI demo):** `F:\Suwayomi-Tsumiru`

> **Note for the Build Agent:** The original machine had no Flutter/Dart SDK installed and limited free disk space (`C:` 0.46 GB, `F:` 14.72 GB), so `dart analyze`, `flutter test`, and `flutter build windows --release` have **not** been executed yet. Clone `https://github.com/Suwayomi/Suwayomi-Tsumiru` (or use the patch/files from `F:\Suwayomi-Tsumiru`), verify with `dart analyze` + `flutter test`, and build the updated Windows executable.

---

## 2. Features Implemented

### A. History Tab Entry Deletion (Non-Destructive to Reading Activity)
Previously, Tsumiru had no delete action in the History tab because `HistoryRepository.getReadingHistory()` queries Suwayomi-Server `chapters` (`lastReadAt > 0` and `isRead || lastPageRead > 0`), and `UpdateChapterPatchInput` in `lib/src/graphql/schema.graphql` has no `lastReadAt` clear mutation.

- **Implementation:**
  - `DBKeys.hiddenHistoryEntries` (`lib/src/constants/db_keys.dart`) stores `mangaId:clearedAtMs` in `SharedPreferences`.
  - `HistoryRepository.getReadingHistory()` (`lib/src/features/history/data/history_repository.dart`) filters out entries where `lastReadAt <= clearedAtMs` (re-appearing automatically if the user reads a newer chapter later).
  - `showHistoryDeleteConfirmDialog` (`lib/src/features/history/presentation/widgets/history_row_menu.dart`) and `chapter_context_menu.dart` (`historyMenu == true`) add **Delete** to both mobile sheets and desktop right-click menus, informing the user that **Reading Activity sessions are preserved** and offering a **Go to Reading Activity** button.

### B. Reading Activity (Multi-Session Tracker + Rereads + New-Chapter Prompt)
- **Domain & Persistence (`lib/src/features/reading_activity/`):**
  - `domain/reading_activity_model.dart`: `ReadingSessionType` (`initial`, `continuation`, `reread`), `ReadingSessionStatus` (`active`, `closed`, `completed`, `abandoned`), `ReadingSession`, and `ReadingActivityState` (caps stored closed sessions at 20).
  - `data/reading_activity_repository.dart`: Persists `webUI_readingActivity` per manga via `WebUiMetaRepository` (syncs with server `manga.meta` and mirrors into `OfflineDatabase`).
  - `presentation/reading_activity_controller.dart`: Plain Riverpod `AsyncNotifierProvider.family` (no `build_runner` required) with:
    - **Lazy inactivity auto-close** (`readingActivityAutoCloseDaysProvider`: 5 / 7 / 10 days, default 7).
    - **Resume Session** (reopens a closed/completed session in-place and pauses any other active session).
    - **Complete Session** (manually closes an active session; increments `rereadCount` only if a `reread` reached `targetEndChapterNumber`).
    - **Delete Session** modal (with an opt-in `"Also remove this series from History tab"` checkbox when deleting the latest session; older sessions leave History untouched).
    - **Clear All** modal (resets sessions & `rereadCount` to 0, with optional History removal checkbox).
    - **Duplicate-scanlator-safe new-chapter detection:** `newChaptersSinceLastClosed()` checks `chapterNumber > lastSession.endChapterNumber` rather than raw chapter counts.
- **UI & Reader Integration:**
  - `presentation/reading_activity_dialog.dart`: Heartbeat icon button (`ReadingActivityButton`) with `+N` new-chapters badge, stats bar (`Sessions`, `Rereads`, `First Read`, `Furthest`), session cards displaying `Ch. X (Date) → Ch. Y (Date)` (or `Reading… (Active now)`), and the **New Chapters Prompt** with:
    - Optional global disable checkbox (`"Don't show this for any entry next time"`, re-enableable via `readingActivityUpdatePromptEnabledProvider`).
    - **Resume Last Session** → extends last session and opens `ReaderRoute` at next unread chapter.
    - **Read New (Recap Ch. X)** → starts `continuation` session and opens `ReaderRoute` at recap chapter.
    - **Reread Whole Series** → resets chapter read marks via `markChaptersRead(..., isRead: false, resetPosition: true)`, starts `reread` session (`rereadCount` stays `0` until finished), and opens `ReaderRoute` at the first chapter.
    - **Cancel** → dismisses without opening the reader.
  - Wired into `lib/src/features/manga_book/presentation/manga_details/widgets/series_header.dart` and `lib/src/features/manga_book/presentation/reader/widgets/reader_wrapper.dart` (`recordChapterRead` on chapter open).
- **Interactive HTML UI Prototype:** `docs/reading-activity-demo.html`

---

## 3. Next Steps for the Build Agent
```bash
git clone https://github.com/Suwayomi/Suwayomi-Tsumiru.git
cd Suwayomi-Tsumiru
# Apply the reading_activity + history delete changes from this handoff
flutter pub get
dart analyze
flutter test
flutter build windows --release
```
Deliver the compiled `build/windows/x64/runner/Release/` output (`tsumiru.exe` + DLLs + `data/`) to the user.
