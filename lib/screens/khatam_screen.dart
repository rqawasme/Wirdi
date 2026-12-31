import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/content.dart';
import '../domain/khatam.dart';
import '../domain/repositories.dart';
import '../providers/data_providers.dart';
import '../providers/khatam.dart';
import '../providers/reading.dart';
import '../routes.dart';
import '../theme/theme.dart';
import '../widgets/ayah_block.dart';
import '../widgets/failure_screen.dart';
import '../widgets/grouped_number.dart';
import '../widgets/voussoir_stripe.dart';

/// The khatam's own page: starting one, and once it is under way, going on
/// with it, changing its goal and ending it.
///
/// One page with two states rather than two pages. There is one khatam at a
/// time, so "the khatam" is always this.
class KhatamScreen extends ConsumerWidget {
  const KhatamScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<(Khatam?, MushafIndex)> loaded = switch ((
      ref.watch(khatamProvider),
      ref.watch(mushafIndexProvider),
    )) {
      (AsyncError(:final Object error, :final StackTrace stackTrace), _) ||
      (
        _,
        AsyncError(:final Object error, :final StackTrace stackTrace),
      ) => AsyncError<(Khatam?, MushafIndex)>(error, stackTrace),
      (
        AsyncValue<Khatam?>(hasValue: true, value: final Khatam? khatam),
        AsyncValue<MushafIndex>(value: final MushafIndex index?),
      ) =>
        AsyncData<(Khatam?, MushafIndex)>((khatam, index)),
      _ => const AsyncLoading<(Khatam?, MushafIndex)>(),
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Khatam'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(VoussoirStripe.ruleHeight),
          child: VoussoirStripe.rule(),
        ),
      ),
      body: switch (loaded) {
        AsyncError(:final Object error, :final StackTrace stackTrace) =>
          FailureScreen(
            title: 'Could not read your khatam',
            error: error,
            stackTrace: stackTrace,
          ),
        AsyncData(value: (null, _)) => const _NotStarted(),
        AsyncData(value: (final Khatam khatam, final MushafIndex index)) =>
          _UnderWay(khatam: khatam, index: index),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

EdgeInsets _pagePadding(BuildContext context) => WirdiMetrics.withSystemBottom(
  context,
  const EdgeInsets.fromLTRB(
    WirdiMetrics.readingColumnPadding,
    WirdiMetrics.space4,
    WirdiMetrics.readingColumnPadding,
    WirdiMetrics.space6,
  ),
);

/// Before one is started: what it is, and the one thing to decide.
class _NotStarted extends ConsumerStatefulWidget {
  const _NotStarted();

  @override
  ConsumerState<_NotStarted> createState() => _NotStartedState();
}

class _NotStartedState extends ConsumerState<_NotStarted> {
  int? _goal = Khatam.defaultDailyGoal;
  bool _starting = false;

  Future<void> _start(int goal) async {
    setState(() => _starting = true);
    final ProviderContainer container = ProviderScope.containerOf(context);
    try {
      await container.read(khatamRepositoryProvider).start(dailyGoal: goal);
      container.invalidate(khatamProvider);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final WirdiTypography type = theme.extension<WirdiTypography>()!;
    final int? goal = _goal;

    return ListView(
      padding: _pagePadding(context),
      children: <Widget>[
        Text(
          'ختمة',
          style: type.arabicChrome,
          textDirection: TextDirection.rtl,
          locale: AyahBlock.arabic,
        ),
        const SizedBox(height: WirdiMetrics.space3),
        Text(
          'Read the Quran from beginning to end, one ayah at a time. It '
          'starts at Al-Fatihah, and your place is kept as you go.',
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: WirdiMetrics.space6),
        Text('Your goal', style: theme.textTheme.titleMedium),
        const SizedBox(height: WirdiMetrics.space1),
        const _GoalNote(),
        const SizedBox(height: WirdiMetrics.space3),
        _GoalPicker(
          initial: Khatam.defaultDailyGoal,
          onChanged: (int? value) => setState(() => _goal = value),
        ),
        const SizedBox(height: WirdiMetrics.space6),
        FilledButton.icon(
          onPressed: goal == null || _starting
              ? null
              : () => unawaited(_start(goal)),
          icon: const Icon(Icons.play_arrow),
          label: const Text('Start khatam'),
        ),
      ],
    );
  }
}

/// While one is under way: the place, the way back into it, and the goal.
class _UnderWay extends ConsumerWidget {
  const _UnderWay({required this.khatam, required this.index});

  final Khatam khatam;
  final MushafIndex index;

  Future<void> _changeGoal(BuildContext context) async {
    final ProviderContainer container = ProviderScope.containerOf(context);
    final int? goal = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext _) => _GoalSheet(current: khatam.dailyGoal),
    );
    if (goal == null || goal == khatam.dailyGoal) return;
    await container
        .read(khatamRepositoryProvider)
        .setDailyGoal(khatam.id, goal);
    container.invalidate(khatamProvider);
  }

  Future<void> _end(BuildContext context) async {
    final ProviderContainer container = ProviderScope.containerOf(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('End your khatam?'),
        content: Text(
          'You have read ${grouped(khatam.ayahsRead)} of '
          '${grouped(index.length)} ayahs. The next khatam starts from '
          'Al-Fatihah.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep reading'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End khatam'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final KhatamRepository khatams = container.read(khatamRepositoryProvider);
    await khatams.end(khatam.id);
    container.invalidate(khatamProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? quiet = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return ListView(
      padding: _pagePadding(context),
      children: <Widget>[
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(WirdiMetrics.space4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text('Your place', style: quiet),
                    const SizedBox(height: WirdiMetrics.space1),
                    Text(
                      khatamPlaceName(
                        khatam,
                        index,
                        ref.watch(surahsProvider).value,
                      ),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: WirdiMetrics.space3),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: WirdiMetrics.space3,
                      children: <Widget>[
                        Text(
                          '${grouped(khatam.ayahsRead)} of '
                          '${grouped(index.length)} ayahs',
                          style: quiet,
                        ),
                        Text('${khatamPercent(khatam, index)}%', style: quiet),
                      ],
                    ),
                  ],
                ),
              ),
              ExcludeSemantics(
                child: VoussoirStripe.progress(
                  value: khatam.ayahsRead / index.length,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: WirdiMetrics.space4),
        FilledButton.icon(
          onPressed: () => Navigator.pushNamed(context, Routes.khatamReader),
          icon: const Icon(Icons.play_arrow),
          label: Text(
            khatam.ayahsRead == 0 ? 'Start reading' : 'Continue reading',
          ),
        ),
        const SizedBox(height: WirdiMetrics.space4),
        const Divider(height: WirdiMetrics.hairline),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Daily goal'),
          subtitle: Text('At least ${_ayahs(khatam.dailyGoal)}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(_changeGoal(context)),
        ),
        const Divider(height: WirdiMetrics.hairline),
        const SizedBox(height: WirdiMetrics.space6),
        OutlinedButton(
          onPressed: () => unawaited(_end(context)),
          child: const Text('End khatam'),
        ),
        const SizedBox(height: WirdiMetrics.space2),
        Text(
          'The next one starts from Al-Fatihah.',
          textAlign: TextAlign.center,
          style: quiet,
        ),
      ],
    );
  }
}

/// `Al-Baqarah 2:163`, the ayah to read next.
String khatamPlaceName(Khatam khatam, MushafIndex index, List<Surah>? surahs) {
  // Clamped for the moment between the last ayah being read and the khatam
  // being read back as over.
  final MushafEntry next =
      index.entries[math.min(khatam.ayahsRead, index.length - 1)];
  final String? name = surahs
      ?.where((Surah s) => s.number == next.surah)
      .firstOrNull
      ?.nameTransliterated;
  return '${name ?? 'Surah'} ${next.surah}:${next.ayah}';
}

/// Rounded down, so nothing short of the last ayah says 100.
int khatamPercent(Khatam khatam, MushafIndex index) =>
    khatam.ayahsRead * 100 ~/ index.length;

String _ayahs(int count) => count == 1 ? '1 ayah' : '${grouped(count)} ayahs';

class _GoalNote extends StatelessWidget {
  const _GoalNote();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Text(
      'The least you’ll read each day. More is always welcome.',
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _GoalSheet extends StatefulWidget {
  const _GoalSheet({required this.current});

  final int current;

  @override
  State<_GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends State<_GoalSheet> {
  late int? _goal = widget.current;

  @override
  Widget build(BuildContext context) {
    final int? goal = _goal;
    return SafeArea(
      child: SingleChildScrollView(
        // Above the keyboard, which the number field brings up.
        padding: EdgeInsets.fromLTRB(
          WirdiMetrics.readingColumnPadding,
          WirdiMetrics.space6,
          WirdiMetrics.readingColumnPadding,
          WirdiMetrics.space4 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Daily goal', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: WirdiMetrics.space1),
            const _GoalNote(),
            const SizedBox(height: WirdiMetrics.space3),
            _GoalPicker(
              initial: widget.current,
              onChanged: (int? value) => setState(() => _goal = value),
            ),
            const SizedBox(height: WirdiMetrics.space4),
            FilledButton(
              onPressed: goal == null
                  ? null
                  : () => Navigator.pop(context, goal),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A number of ayahs a day, nudged with the buttons or typed over.
///
/// The number is a field and not only a label: from 20 to 200 is a lot of
/// presses of a plus.
class _GoalPicker extends StatefulWidget {
  const _GoalPicker({required this.initial, required this.onChanged});

  /// No day has more ayahs in it than the Quran does.
  static const int max = 6236;

  final int initial;

  /// Null while what is in the field is not a goal: empty, zero or past [max].
  final ValueChanged<int?> onChanged;

  @override
  State<_GoalPicker> createState() => _GoalPickerState();
}

class _GoalPickerState extends State<_GoalPicker> {
  late final TextEditingController _field = TextEditingController(
    text: '${widget.initial}',
  );

  /// What the buttons count from: the last number that was a goal.
  late int _last = widget.initial;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _typed(String text) {
    final int? value = int.tryParse(text);
    final bool valid = value != null && value >= 1 && value <= _GoalPicker.max;
    setState(() {
      if (valid) _last = value;
    });
    widget.onChanged(valid ? value : null);
  }

  void _nudge(int by) {
    final int next = (_last + by).clamp(1, _GoalPicker.max);
    _field.text = '$next';
    _typed(_field.text);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final WirdiTypography type = theme.extension<WirdiTypography>()!;

    return _Card(
      child: Padding(
        padding: const EdgeInsets.all(WirdiMetrics.space4),
        child: Row(
          children: <Widget>[
            IconButton.outlined(
              icon: const Icon(Icons.remove),
              tooltip: 'One fewer',
              onPressed: _last > 1 ? () => _nudge(-1) : null,
            ),
            Expanded(
              child: Column(
                children: <Widget>[
                  TextField(
                    controller: _field,
                    onChanged: _typed,
                    textAlign: TextAlign.center,
                    style: type.counter,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(4),
                    ],
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isCollapsed: true,
                    ),
                  ),
                  Text(
                    'ayahs a day',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton.outlined(
              icon: const Icon(Icons.add),
              tooltip: 'One more',
              onPressed: _last < _GoalPicker.max ? () => _nudge(1) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: WirdiMetrics.card,
        side: BorderSide(
          color: scheme.outlineVariant,
          width: WirdiMetrics.hairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
