# Reader Image-Loading Research & Critic-Hardened Optimization Plan

**Status:** Saved for future implementation (not applied in code yet because **Download Ahead** resolved the immediate wait for the current workflow).  
**Target Codebase:** `F:\Suwayomi-Tsumiru` (`lib/src/features/manga_book/presentation/reader/...`, `lib/src/widgets/...`, `lib/src/utils/network/...`)

---

## 1. Observed Symptoms & Root-Cause Evidence (Logs + Cache + Source)

From `C:\Users\ADITYA\AppData\Roaming\com.suwayomi\Tsumiru\local-server\logs\local-server.log`, `libCachedImageData.json`, and `crash.log` while reading `manga/51` (*Player Who Returned 10,000 Years Later*, `sourceId = 734865402529567092`):

1. **Upstream Host Stalls / Body-Stream Timeouts (`SocketTimeoutException` / `Http2Stream$StreamTimeout`):**
   - `local-server.log` recorded **12 `SocketTimeoutException` / `Http2Stream$StreamTimeout` failures** on uncached `ch50` (`15:34:22`–`15:35:15`).
   - Importantly, `TimeoutHttpClient.send` (`lib/src/utils/network/timeout_http_client.dart`) only wraps **header/response arrival** in `.timeout(timeout)` — once HTTP headers arrive, slow or stalled body streams can hang indefinitely.
2. **Strictly Serial Prefetch (`1 page at a time`):**
   - `prefetchPagesFrom` in `lib/src/features/manga_book/presentation/reader/widgets/reader_mode/infinity_continuous/multichapter_continuous_reader_mode.dart` loops `for (final i in order) { await decodeAndCacheHeight(urls[i], gen); }`.
   - Observed server chapter-fetch wall times in logs: `ch51` ~35s, `ch52` ~2m 30s, `ch53` ~3m 15s, `ch54` ~2m 05s. One slow image stalls every page behind it.
3. **Why "Download Ahead" Worked Once Seeded (`download_ahead.dart`):**
   - `chapterIdsForDownloadAhead` in `lib/src/features/manga_book/presentation/reader/utils/download_ahead.dart` intentionally returns `[]` unless **BOTH** `chapter.user.isDownloaded == true` **AND** `nextChapter.user.isDownloaded == true` (plus `(pageIndex + 1) / chapter.pageCount > 0.25`).
   - So opening an un-downloaded chapter will **not** trigger Download Ahead until the current chapter and the immediately next chapter are already downloaded.
4. **Hardcoded Backward Chapter Retention / Memory Pressure on Low-Spec PCs:**
   - Decoded strips (`_keptStrips`), `PaintingBinding.instance.imageCache`, and `NativePageDecoder` caches should not accumulate unlimited backward chapters on a low-spec PC, yet trimming `loadedChapters` itself would break `ScrollablePositionedList` indices and cause scroll jumps.
5. **Double-Fetch on Error (`TallPageImage`):**
   - `TallPageImage` (`tall_page_image.dart`) is a plain `HookWidget`. When probing/decoding fails (`!cut || failed.value || source == null`), it returns `fallback` (`ServerImage`), triggering a **second network request** for the same failing page and lacking automatic registration in `failedReaderPageReloadsProvider`.
6. **Windows Reader Image Cache & Verbose Timing Gap:**
   - `createServerPageCacheManager()` in `lib/src/widgets/cover_cache/cover_cache_manager_io.dart` returns a bare `DefaultCacheManager()` on Windows (`!Platform.isLinux && !Platform.isAndroid`), with small default capacity (`200` objects) and no dedicated reader config or `recordDetail(...)` timing logs.
   - `crash.log.detailed` stays empty for page image latency because `ServerImage`, `DefaultCacheManager`, and `TallPageImage` do not emit `recordDetail(...)` timing traces.
   - *(Confirmed clean)* `ReadingActivity` did **not** cause any image-loading slowness.

---

## 2. User Constraints & Preferences to Preserve

1. **Strict forward reading order:** Never fetch/display pages out of order (`page 0 -> 1 -> 2 -> ...`); preserve `buildContinuousPrefetchOrder` ordering.
2. **Low-spec PC friendly:** Do **not** launch many concurrent workers that spike CPU/RAM/network.
3. **Retain only 2 chapters behind in memory:** Prioritize forward chapters while freeing decoded memory for chapters more than **2 chapters behind** `currentVisibleChapter`.
4. **Eliminate double-fetches + add bounded auto-retry.**
5. **Dedicated Windows reader cache/HTTP config + diagnostics (`recordDetail`).**

---

## 3. Critic-Hardened 5-Part Implementation Plan (Ready for Future Use)

1. **Bounded Serial/Dual Pipeline (No Worker Flood):**
   - Share a **2-concurrent network download semaphore + 1-at-a-time native decode/probe lock** across `prefetchPagesFrom`, `_probeTallPage`, and `serverPageFilePath` (`tall_page_image.dart`, `multichapter_continuous_reader_mode.dart`, `server_image.dart`).
   - Keep strict `0 -> 1 -> 2 -> ...` forward order (skip backward chapters in `buildContinuousPrefetchOrder` in `reader_load_ahead.dart` when scrolling forward), and silently pre-warm `nextChapter` page URLs at ~50% progress.
2. **Memory Eviction for `> 2` Backward Chapters (Zero Scroll Jump):**
   - Do **not** remove entries from `loadedChapters` (avoids `ScrollablePositionedList` index desync/jump).
   - Instead, evict `_keptStrips`, relevant `PaintingBinding.instance.imageCache` entries, and `NativePageDecoder.clearMemoryCache()` for chapters `> 2` chapters behind `currentVisibleChapter`.
3. **Eliminate `TallPageImage` Double-Fetch + Bounded Auto-Retry:**
   - Convert `TallPageImage` (`tall_page_image.dart`) to `HookConsumerWidget`.
   - When `_probeTallPage` fails on a network/decode error, do **not** fall back to rendering `ServerImage` (which re-fetches the broken URL). Instead register in `failedReaderPageReloadsProvider`, reuse `reloadServerImage` (evict + `refreshUiAccessTokenIfDue`), track `retryAttempt` via `useMemoized`, and run a bounded transient auto-retry before showing the manual retry tile.
4. **Dedicated Windows Reader Cache Config & Streaming Timeout:**
   - In `cover_cache_manager_io.dart`, instantiate `_ServerPageCacheManager(Config(DefaultCacheManager.key, maxNrOfCacheObjects: 800))` on Windows too (rather than bare `DefaultCacheManager()`).
   - Keep `TimeoutHttpClient` retries conservative (`retries: 0` inside HTTP layer to avoid `2 x 3` retry multiplication with higher-level retries) and wrap the **response body stream** with a **30s inactivity timeout** + `recordDetail` full-transfer timing logs (keeping `verticalCacheMultiplier` at `>= 1.5`, default `2.0`).
5. **Verification Plan When Implemented:**
   - Verify with `flutter analyze`, reader/cache unit & widget tests, and live Windows reader testing with `crash.log.detailed` enabled to confirm `recordDetail` timings, zero double-fetches, bounded <= 2 download concurrency, and stable scroll indices when backward chapters are evicted.
