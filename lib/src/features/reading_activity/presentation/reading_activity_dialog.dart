import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import '../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../manga_book/widgets/chapter_actions/chapter_bulk_actions.dart';
import '../domain/reading_activity_model.dart';
import 'reading_activity_controller.dart';

String _formatDate(int ms) {
  if (ms <= 0) return '—';
  return DateFormat.MMMd().format(DateTime.fromMillisecondsSinceEpoch(ms));
}

String _formatChapterNum(double n) =>
    n == n.roundToDouble() ? n.toInt().toString() : n.toString();

class ReadingActivityButton extends ConsumerWidget {
  const ReadingActivityButton({super.key, required this.mangaId});

  final int mangaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(readingActivityProvider(mangaId)).value;
    final chapters =
        ref.watch(mangaChapterListProvider(mangaId: mangaId)).value ??
        const <ChapterDto>[];
    final promptEnabled = ref.watch(readingActivityUpdatePromptEnabledProvider);
    final newChapters = activity != null && promptEnabled
        ? ReadingActivityController.newChaptersSinceLastClosed(
            activity,
            chapters,
          )
        : const <ChapterDto>[];

    return Tooltip(
      message: 'Reading Activity',
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          IconButton.outlined(
            onPressed: () => showReadingActivityDialog(context, ref, mangaId),
            icon: Icon(
              FluentIcons.pulse_24_regular,
              color: newChapters.isNotEmpty
                  ? context.colorScheme.tertiary
                  : context.colorScheme.primary,
            ),
          ),
          if (newChapters.isNotEmpty)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: context.colorScheme.tertiary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '+${newChapters.length}',
                  style: context.textTheme.labelSmall?.copyWith(
                    color: context.colorScheme.onTertiary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> showReadingActivityDialog(
  BuildContext context,
  WidgetRef ref,
  int mangaId,
) => showDialog<void>(
  context: context,
  builder: (_) => _ReadingActivityDialog(mangaId: mangaId),
);

class _ReadingActivityDialog extends ConsumerStatefulWidget {
  const _ReadingActivityDialog({required this.mangaId});

  final int mangaId;

  @override
  ConsumerState<_ReadingActivityDialog> createState() =>
      _ReadingActivityDialogState();
}

class _ReadingActivityDialogState
    extends ConsumerState<_ReadingActivityDialog> {
  bool _promptDismissed = false;

  @override
  Widget build(BuildContext context) {
    final activityAsync = ref.watch(readingActivityProvider(widget.mangaId));
    final chapters =
        ref.watch(mangaChapterListProvider(mangaId: widget.mangaId)).value ??
        const <ChapterDto>[];
    final sortedAsc = [...chapters]
      ..sort((a, b) => a.chapterNumber.compareTo(b.chapterNumber));
    final timeoutDays = ref.watch(readingActivityAutoCloseDaysProvider);
    final promptEnabled = ref.watch(readingActivityUpdatePromptEnabledProvider);

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: activityAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Failed to load reading activity: $e'),
            data: (activity) {
              final newChapters = !_promptDismissed && promptEnabled
                  ? ReadingActivityController.newChaptersSinceLastClosed(
                      activity,
                      sortedAsc,
                    )
                  : const <ChapterDto>[];
              final highestChapterNum = sortedAsc.isEmpty
                  ? activity.highestReadChapterNumber
                  : sortedAsc.last.chapterNumber;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(FluentIcons.pulse_24_regular),
                      const SizedBox(width: 8),
                      Text(
                        'Reading Activity',
                        style: context.textTheme.titleLarge,
                      ),
                      const Spacer(),
                      DropdownButton<int>(
                        value: const [5, 7, 10].contains(timeoutDays)
                            ? timeoutDays
                            : 7,
                        underline: const SizedBox.shrink(),
                        items: const [5, 7, 10]
                            .map(
                              (d) => DropdownMenuItem(
                                value: d,
                                child: Text('Auto-close: ${d}d'),
                              ),
                            )
                            .toList(),
                        onChanged: (d) {
                          if (d != null) {
                            ref
                                .read(
                                  readingActivityAutoCloseDaysProvider.notifier,
                                )
                                .setDays(d);
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _StatsRow(activity: activity),
                  const SizedBox(height: 12),
                  if (newChapters.isNotEmpty) ...[
                    _NewChaptersPromptCard(
                      mangaId: widget.mangaId,
                      activity: activity,
                      sortedChaptersAsc: sortedAsc,
                      newChapters: newChapters,
                      onDismiss: () => setState(() => _promptDismissed = true),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () {
                          final firstNum = sortedAsc.isEmpty
                              ? 1.0
                              : sortedAsc.first.chapterNumber;
                          ref
                              .read(
                                readingActivityProvider(
                                  widget.mangaId,
                                ).notifier,
                              )
                              .startNewSession(
                                type: activity.sessions.isEmpty
                                    ? ReadingSessionType.initial
                                    : ReadingSessionType.reread,
                                startChapterNumber: firstNum,
                                targetEndChapterNumber: highestChapterNum > 0
                                    ? highestChapterNum
                                    : firstNum,
                              );
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('New Session'),
                      ),
                      const SizedBox(width: 8),
                      if (activity.sessions.isNotEmpty)
                        TextButton.icon(
                          onPressed: () => _confirmClearAll(context),
                          icon: Icon(
                            FluentIcons.delete_24_regular,
                            color: context.colorScheme.error,
                          ),
                          label: Text(
                            'Clear All',
                            style: TextStyle(color: context.colorScheme.error),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: activity.sessions.isEmpty
                        ? const Center(
                            child: Text(
                              'No reading sessions recorded yet.',
                            ),
                          )
                        : ListView.separated(
                            itemCount: activity.sessions.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final session = activity.sessions[idx];
                              final isLatest =
                                  idx == activity.sessions.length - 1;
                              return _SessionCard(
                                session: session,
                                onResume: () => ref
                                    .read(
                                      readingActivityProvider(
                                        widget.mangaId,
                                      ).notifier,
                                    )
                                    .resumeSession(
                                      session.id,
                                      extendTargetChapterNumber:
                                          highestChapterNum,
                                    ),
                                onComplete: () => ref
                                    .read(
                                      readingActivityProvider(
                                        widget.mangaId,
                                      ).notifier,
                                    )
                                    .completeSession(session.id),
                                onDelete: () => _confirmDeleteSession(
                                  context,
                                  session,
                                  isLatest,
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteSession(
    BuildContext context,
    ReadingSession session,
    bool isLatest,
  ) async {
    var alsoHistory = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Delete Session #${session.id}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isLatest
                    ? 'You are deleting the latest session (Ch. ${_formatChapterNum(session.startChapterNumber)} (${_formatDate(session.startDateMs)}) → ${session.isActive ? 'Active' : 'Ch. ${_formatChapterNum(session.endChapterNumber)} (${_formatDate(session.endDateMs)})'}).'
                    : 'You are deleting an older session. Your newer session and History tab entry will not be affected.',
              ),
              if (isLatest) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: alsoHistory,
                  onChanged: (v) =>
                      setDialogState(() => alsoHistory = v ?? false),
                  title: const Text('Also remove this series from History tab'),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.l10n.delete),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await ref
          .read(readingActivityProvider(widget.mangaId).notifier)
          .deleteSession(session.id, alsoRemoveFromHistory: alsoHistory);
    }
  }

  Future<void> _confirmClearAll(BuildContext context) async {
    var alsoHistory = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Clear All Reading Activity?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This will permanently delete all sessions and reset the reread count to 0 for this manga.',
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: alsoHistory,
                onChanged: (v) =>
                    setDialogState(() => alsoHistory = v ?? false),
                title: const Text('Also remove this series from History tab'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Clear All'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await ref
          .read(readingActivityProvider(widget.mangaId).notifier)
          .clearAll(alsoRemoveFromHistory: alsoHistory);
    }
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.activity});

  final ReadingActivityState activity;

  @override
  Widget build(BuildContext context) {
    Widget tile(String label, String value) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: context.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: context.textTheme.labelSmall),
            const SizedBox(height: 2),
            Text(
              value,
              style: context.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );

    return Row(
      children: [
        tile('Sessions', '${activity.sessions.length}'),
        const SizedBox(width: 8),
        tile('Rereads', '${activity.rereadCount}'),
        const SizedBox(width: 8),
        tile('First Read', _formatDate(activity.firstReadDateMs ?? 0)),
        const SizedBox(width: 8),
        tile(
          'Furthest',
          activity.highestReadChapterNumber > 0
              ? 'Ch. ${_formatChapterNum(activity.highestReadChapterNumber)}'
              : '—',
        ),
      ],
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.onResume,
    required this.onComplete,
    required this.onDelete,
  });

  final ReadingSession session;
  final VoidCallback onResume;
  final VoidCallback onComplete;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final active = session.isActive;
    final endText = active
        ? 'Reading… (Active now)'
        : 'Ch. ${_formatChapterNum(session.endChapterNumber)} (${_formatDate(session.endDateMs)})';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: active
            ? cs.primaryContainer.withValues(alpha: 0.25)
            : cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active ? cs.primary : cs.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Session #${session.id} · ${session.status.name.toUpperCase()}',
                style: context.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (session.type == ReadingSessionType.reread) ...[
                const SizedBox(width: 8),
                Text(
                  'REREAD',
                  style: context.textTheme.labelSmall?.copyWith(
                    color: cs.tertiary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const Spacer(),
              Text(
                active
                    ? 'Started ${_formatDate(session.startDateMs)}'
                    : '${_formatDate(session.startDateMs)} → ${_formatDate(session.endDateMs)}',
                style: context.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Ch. ${_formatChapterNum(session.startChapterNumber)} (${_formatDate(session.startDateMs)}) → $endText',
            style: context.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
          if (session.note != null) ...[
            const SizedBox(height: 4),
            Text(session.note!, style: context.textTheme.bodySmall),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              if (active)
                FilledButton.tonal(
                  onPressed: onComplete,
                  child: const Text('Complete Session'),
                )
              else
                FilledButton.tonal(
                  onPressed: onResume,
                  child: const Text('Resume Session'),
                ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: onDelete,
                child: Text(
                  context.l10n.delete,
                  style: TextStyle(color: cs.error),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NewChaptersPromptCard extends ConsumerWidget {
  const _NewChaptersPromptCard({
    required this.mangaId,
    required this.activity,
    required this.sortedChaptersAsc,
    required this.newChapters,
    required this.onDismiss,
  });

  final int mangaId;
  final ReadingActivityState activity;
  final List<ChapterDto> sortedChaptersAsc;
  final List<ChapterDto> newChapters;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = activity.latestSession!;
    final highestNum = sortedChaptersAsc.last.chapterNumber;
    final recapChapter = sortedChaptersAsc.firstWhere(
      (c) => c.chapterNumber >= last.endChapterNumber,
      orElse: () => newChapters.first,
    );
    final firstChapter = sortedChaptersAsc.first;
    final promptEnabled = ref.watch(readingActivityUpdatePromptEnabledProvider);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colorScheme.tertiaryContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colorScheme.tertiary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'New chapters since your last session (+${newChapters.length})',
            style: context.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: !promptEnabled,
                  onChanged: (v) => ref
                      .read(readingActivityUpdatePromptEnabledProvider.notifier)
                      .setEnabled(!(v ?? false)),
                  title: const Text(
                    "Don't show this for any entry next time (re-enable in Settings)",
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: () async {
                  await ref
                      .read(readingActivityProvider(mangaId).notifier)
                      .resumeSession(
                        last.id,
                        extendTargetChapterNumber: highestNum,
                      );
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  ReaderRoute(
                    mangaId: mangaId,
                    chapterId: newChapters.first.id,
                    showReaderLayoutAnimation: true,
                  ).push(context);
                },
                child: const Text('Resume Last Session'),
              ),
              FilledButton.tonal(
                onPressed: () async {
                  await ref
                      .read(readingActivityProvider(mangaId).notifier)
                      .startNewSession(
                        type: ReadingSessionType.continuation,
                        startChapterNumber: recapChapter.chapterNumber,
                        targetEndChapterNumber: highestNum,
                        note:
                            'Recap from Ch. ${_formatChapterNum(recapChapter.chapterNumber)}',
                      );
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  ReaderRoute(
                    mangaId: mangaId,
                    chapterId: recapChapter.id,
                    showReaderLayoutAnimation: true,
                  ).push(context);
                },
                child: Text(
                  'Read New (Recap Ch. ${_formatChapterNum(recapChapter.chapterNumber)})',
                ),
              ),
              OutlinedButton(
                onPressed: () async {
                  final readChapters = sortedChaptersAsc
                      .where((c) => c.user.isRead || c.user.lastPageRead > 0)
                      .toList();
                  if (readChapters.isNotEmpty) {
                    await markChaptersRead(
                      context: context,
                      ref: ref,
                      chapters: readChapters,
                      isRead: false,
                      showUndoToast: false,
                      refresh: (_) async => ref.invalidate(
                        mangaChapterListProvider(mangaId: mangaId),
                      ),
                    );
                  }
                  await ref
                      .read(readingActivityProvider(mangaId).notifier)
                      .startNewSession(
                        type: ReadingSessionType.reread,
                        startChapterNumber: firstChapter.chapterNumber,
                        targetEndChapterNumber: highestNum,
                        note: 'Reread whole series',
                      );
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  ReaderRoute(
                    mangaId: mangaId,
                    chapterId: firstChapter.id,
                    showReaderLayoutAnimation: true,
                  ).push(context);
                },
                child: const Text('Reread Whole Series'),
              ),
              TextButton(
                onPressed: onDismiss,
                child: Text(context.l10n.cancel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
