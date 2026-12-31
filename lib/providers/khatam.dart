import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/content.dart';
import '../domain/date_key.dart';
import '../domain/khatam.dart';
import 'data_providers.dart';
import 'reading.dart';
import 'streak.dart';

/// The khatam being read, or null when there is none.
///
/// After anything that writes one, call `refreshAfterKhatamWrite`, which
/// invalidates this and what else follows from it.
final FutureProvider<Khatam?> khatamProvider = FutureProvider<Khatam?>(
  (Ref ref) => ref.watch(khatamRepositoryProvider).active(),
  name: 'khatam',
);

/// Where every surah, hizb and juz falls. Read once and held: the content does
/// not change while the app is open.
final FutureProvider<MushafIndex> mushafIndexProvider =
    FutureProvider<MushafIndex>(
      (Ref ref) => ref.watch(contentRepositoryProvider).mushafIndex(),
      name: 'mushafIndex',
    );

/// The khatam as everything outside the reader shows it: its place by name,
/// how far through that is, and today.
///
/// One of these for Home, the tile, the khatam's page and the tracker, so that
/// four places cannot come to four answers.
@immutable
final class KhatamSummary {
  const KhatamSummary({
    required this.khatam,
    required this.place,
    required this.total,
    required this.readToday,
    required this.goalReached,
  });

  final Khatam khatam;

  /// `Al-Baqarah 2:163`, the ayah to read next.
  final String place;

  /// Ayahs in the Quran.
  final int total;

  final int readToday;

  /// Today's.
  final bool goalReached;

  int get ayahsRead => khatam.ayahsRead;

  int get dailyGoal => khatam.dailyGoal;

  double get fraction => ayahsRead / total;

  /// Rounded down, so nothing short of the last ayah says 100.
  int get percent => ayahsRead * 100 ~/ total;
}

/// Null when there is no khatam.
final FutureProvider<KhatamSummary?>
khatamSummaryProvider = FutureProvider<KhatamSummary?>((Ref ref) async {
  final Future<MushafIndex> indexing = ref.watch(mushafIndexProvider.future);
  final Future<List<Surah>> naming = ref.watch(surahsProvider.future);
  final String todayKey = dateKey(ref.watch(clockProvider)());
  final Khatam? khatam = await ref.watch(khatamProvider.future);
  final MushafIndex index = await indexing;
  final List<Surah> surahs = await naming;
  if (khatam == null) return null;

  final MushafEntry next =
      index.entries[math.min(khatam.ayahsRead, index.length - 1)];
  final Surah surah = surahs.firstWhere((Surah s) => s.number == next.surah);
  final KhatamDay? today = khatam.today?.dateKey == todayKey
      ? khatam.today
      : null;

  return KhatamSummary(
    khatam: khatam,
    place: '${surah.nameTransliterated} ${next.surah}:${next.ayah}',
    total: index.length,
    readToday: today?.read ?? 0,
    goalReached: today?.goalReached ?? false,
  );
}, name: 'khatamSummary');
