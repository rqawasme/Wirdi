import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wirdi/data/content_database.dart';
import 'package:wirdi/data/content_stamp.dart';
import 'package:wirdi/data/repositories/drift_collection_repository.dart';
import 'package:wirdi/data/repositories/drift_content_repository.dart';
import 'package:wirdi/data/user_database.dart';
import 'package:wirdi/domain/domain.dart';
import 'package:wirdi/quran/arabic_text.dart';

/// Runs the data layer against the database the Python pipeline actually
/// builds, when there is one.
///
/// `content/build/content.db` is gitignored — it carries licensed Quran text —
/// so this file skips itself when the database has not been built. Build it
/// with `python3 content/scripts/build_content.py` and these run.
///
/// Everything else in the suite uses fixtures. This is the one place that
/// checks the fixtures are not lying about the shape of the real thing.
void main() {
  final File file = File('content/build/content.db');

  group(
    'against the database the pipeline builds',
    () => _tests(file),
    skip: file.existsSync()
        ? false
        : 'no ${file.path} — run content/scripts/build_content.py',
  );
}

void _tests(File file) {
  late ContentDatabase content;
  late UserDatabase user;

  setUp(() async {
    content = ContentDatabase.openReadOnly(file);
    user = UserDatabase.memory();
  });

  tearDown(() async {
    await content.close();
    await user.close();
  });

  test('meta.schema_version is the one this code expects', () async {
    await content.assertSchemaVersion();
  });

  test('a khatam counts to the right milestones', () async {
    final MushafIndex index = await DriftContentRepository(
      content,
    ).mushafIndex();
    expect(index.length, 6236);

    // 2:163, with 7 of Al-Fatihah and 162 of Al-Baqarah behind the reader.
    final MushafPlace place = index.placeAt(169);
    expect(place.entry, (surah: 2, ayah: 163, juz: 2, hizb: 3));
    expect(place.surah.left, 124);
    expect(place.hizb.left, 40);
    expect(place.juz.left, 90);
    expect(place.khatam.left, 6067);

    // Every juz, hizb and surah is finished exactly once on the way through.
    final Map<Type, int> finished = <Type, int>{};
    for (int i = 0; i < index.length; i++) {
      for (final Milestone m in index.finishedBy(i)) {
        finished[m.runtimeType] = (finished[m.runtimeType] ?? 0) + 1;
      }
    }
    expect(finished[JuzFinished], 30);
    expect(finished[SurahFinished], 114);
    // The other thirty end with their juz.
    expect(finished[HizbFinished], 30);
  });

  test('the Quran is all there, and ids follow the rule', () async {
    final ContentRepository repo = DriftContentRepository(content);

    expect(await repo.surahs(), hasLength(114));
    expect((await repo.surah(2)).ayahCount, 286);
    expect((await repo.surah(9)).hasBismillah, isFalse);

    final List<Ayah> baqarah = await repo.ayahsForSurah(2);
    expect(baqarah, hasLength(286));
    for (final Ayah ayah in baqarah) {
      expect(ayah.id, ayah.surahNumber * 1000 + ayah.ayahNumber);
    }

    expect(await repo.ayahRange(2, 285, 999), hasLength(2));
  });

  test('the verse transliteration is credited', () async {
    final ContentRepository repo = DriftContentRepository(content);
    final ContentMetadata meta = await repo.metadata();
    final Ayah first = (await repo.ayahRange(1, 1, 1)).single;

    // Shown under every verse, so the About sheet has to say where it is from.
    expect(first.transliteration, isNotNull);
    expect(meta.transliterationEdition, isNotNull);
  });

  test('bundledContentStamp describes the content that was built', () async {
    final ContentRepository repo = DriftContentRepository(content);
    final ContentMetadata meta = await repo.metadata();

    // `tool/sync_content_asset.sh` writes lib/data/content_stamp.dart when it
    // copies the database into the asset bundle, and the app trusts it to
    // decide whether an update brought new content. Left stale it would decide
    // wrongly and silently: the copy in application support would be kept, and
    // the release would land with the user still reading the old content.
    expect(
      bundledContentStamp,
      '${meta.contentVersion} ${meta.contentChecksum}',
      reason:
          'lib/data/content_stamp.dart is stale — '
          'run tool/sync_content_asset.sh',
    );
  });

  test('every built-in collection resolves', () async {
    final CollectionRepository repo = DriftCollectionRepository(
      content: content,
      user: user,
    );

    final List<CollectionSummary> all = await repo.all();
    expect(all, isNotEmpty);

    for (final CollectionSummary summary in all) {
      final ResolvedCollection resolved = await repo.resolve(summary.id);
      expect(
        resolved.unresolved,
        isEmpty,
        reason: '${summary.id.canonical} has items pointing at nothing',
      );
      expect(resolved.entries, isNotEmpty);

      // Positions come back ascending, and a repeat block never nests.
      int previous = 0;
      for (final CollectionEntry entry in resolved.entries) {
        expect(entry.position, greaterThan(previous));
        previous = entry is RepeatBlock
            ? entry.entries.last.position
            : entry.position;
      }
    }
  });

  test('the authored collections are the ones that ship', () async {
    final CollectionRepository repo = DriftCollectionRepository(
      content: content,
      user: user,
    );

    // By id and by name: an id is what a user's commitment points at, and a
    // name is what they look for. Renumbering one silently repoints saved
    // commitments at different content, which is the whole reason ids here are
    // authored rather than generated.
    expect(
      <String>[
        for (final CollectionSummary s in await repo.all()) s.id.canonical,
      ],
      containsAll(<String>[
        'b:2',
        'b:3',
        'b:4',
        'b:5',
        'b:6',
        'b:7',
        'b:16',
        'b:17',
        'b:18',
        'b:19',
        'b:20',
        'b:21',
        'b:22',
        'b:23',
        'b:24',
        'b:25',
        'b:26',
      ]),
    );
    expect(
      <String>[for (final CollectionSummary s in await repo.all()) s.name],
      containsAll(<String>[
        'Wird of Imam al-Nawawi',
        'Morning adhkar',
        'Evening adhkar',
        'al-Wird al-Latif (morning)',
        'al-Wird al-Latif (evening)',
        'Hizb al-Bahr',
        'Wazifa ash-Shadhiliyya',
        'Wird as-Sakran',
        'Hizb al-Nasr (al-Haddad)',
        'Hizb al-Nasr (al-Shadhili)',
        'Dua al-Nasiri',
        'Ratib al-Haddad',
        'Ratib al-Attas',
        'Waking up from sleep',
        "Dala'il al-Khayrat — Opening Supplication",
        "Dala'il al-Khayrat — Supplication of Intention",
        "Dala'il al-Khayrat — Supplication of Completion",
      ]),
    );
  });

  test("Dala'il al-Khayrat is one series: a part a day, and the supplications "
      'said around them', () {
    return Future<void>(() async {
      final CollectionRepository repo = DriftCollectionRepository(
        content: content,
        user: user,
      );
      final List<CollectionSummary> all = await repo.all();
      final List<CollectionSummary> parts = <CollectionSummary>[
        for (final CollectionSummary s in all)
          if (s.series?.name == "Dala'il al-Khayrat") s,
      ];

      // Seven days, and four supplications on none of them — the opening,
      // the intention, the closing and the completion. The list draws the
      // eleven as one row with the week on it.
      expect(
        <int?>[for (final CollectionSummary p in parts) p.series!.weekday],
        unorderedEquals(<int?>[
          DateTime.monday,
          DateTime.tuesday,
          DateTime.wednesday,
          DateTime.thursday,
          DateTime.friday,
          DateTime.saturday,
          DateTime.sunday,
          null,
          null,
          null,
          null,
        ]),
      );
      // Every collection named for it is in it: one left out would be a row
      // of its own beside the series, which is what the series is for
      // avoiding.
      expect(
        <String>[
          for (final CollectionSummary s in all)
            if (s.name.startsWith("Dala'il al-Khayrat")) s.name,
        ],
        unorderedEquals(<String>[
          for (final CollectionSummary p in parts) p.name,
        ]),
      );
      // Part 1 is Monday's, which is how the week strip lines them up.
      expect(
        parts
            .firstWhere(
              (CollectionSummary p) => p.series!.weekday == DateTime.monday,
            )
            .name,
        contains('Part 1'),
      );
      // Nothing else is part of a series.
      expect(
        all.where(
          (CollectionSummary s) =>
              s.series != null && s.series!.name != "Dala'il al-Khayrat",
        ),
        isEmpty,
      );
    });
  });

  test('the adhkar collections reference the Quran rather than repeat it', () {
    return Future<void>(() async {
      final CollectionRepository repo = DriftCollectionRepository(
        content: content,
        user: user,
      );

      for (final int id in <int>[3, 4]) {
        final ResolvedCollection resolved = await repo.resolve(
          BuiltinCollectionId(id),
        );
        // A built-in cannot name a dhikr out of somebody's user.db, so every
        // ref here is a ContentRef and the pattern drops nothing.
        final Set<ContentType> kinds = <ContentType>{
          for (final CollectionEntry entry in resolved.entries)
            if (entry case CollectionItemEntry(
              ref: ContentRef(:final ContentType type),
            ))
              type,
        };

        // Al-Ikhlas, al-Falaq and al-Nas are surah items in both; the evening
        // adds the last two verses of al-Baqarah. Transcribing any of that a
        // second time is what these assert against.
        expect(
          kinds,
          contains(ContentType.surah),
          reason: 'collection $id lost its surah items',
        );
        expect(kinds, contains(ContentType.dhikr));
      }

      // The evening ends on 2:285-286, which the authored range expands to two
      // ayah items at build time.
      final ResolvedCollection evening = await repo.resolve(
        const BuiltinCollectionId(4),
      );
      expect(
        <int>[
          for (final CollectionEntry entry in evening.entries)
            if (entry is AyahItem) entry.ayah.id,
        ],
        <int>[2285, 2286],
      );
    });
  });

  test(
    'ArabicText.simplify agrees with the Python that built text_simple',
    () async {
      // The automated half of the matched pair. `ayahs.text_simple` is
      // `simplify_arabic(text_uthmani)` as the content build wrote it; folding
      // the same column in Dart has to land on the same string, character for
      // character, or the dhikr search folds differently from the column it will
      // one day be matched against.
      //
      // Six thousand rows of real Arabic, which is a far wider net than any
      // hand-written case: every mark that occurs in the mushaf is in here
      // somewhere.
      final List<AyahRow> rows = await content.select(content.ayahs).get();
      expect(rows, isNotEmpty);

      for (final AyahRow row in rows) {
        expect(
          ArabicText.simplify(row.textUthmani),
          row.textSimple,
          reason:
              'ayah ${row.surahNumber}:${row.ayahNumber} folds differently in '
              'Dart than it did in content/scripts/import_quran.py',
        );
      }
    },
  );

  test(
    'every dhikr in the build is readable, and there are all of them',
    () async {
      final ContentRepository repo = DriftContentRepository(content);
      final List<Dhikr> adhkar = await repo.adhkar();

      // What the flat dhikr picker holds in memory while it is open.
      expect(adhkar.length, greaterThan(400));
      final List<int> ids = <int>[
        for (final Dhikr d in adhkar)
          if (d.ref case ContentRef(:final int id)) id,
      ];
      expect(ids, hasLength(adhkar.length));
      expect(ids, orderedEquals(<int>[...ids]..sort()));
      for (final Dhikr dhikr in adhkar) {
        expect(dhikr.textArabic, isNotEmpty);
        expect(dhikr.translation, isNotEmpty);
      }
    },
  );

  test('folding a real dhikr drops its marks and keeps its letters', () async {
    final ContentRepository repo = DriftContentRepository(content);
    final List<Dhikr> adhkar = await repo.adhkar();

    // The search's whole premise: nobody types the harakat, and the text
    // carries them. At least some of the library must actually be vocalised,
    // or the fold is guarding against nothing.
    final Iterable<Dhikr> vocalised = adhkar.where(
      (Dhikr d) => ArabicText.simplify(d.textArabic) != d.textArabic,
    );
    expect(vocalised, isNotEmpty);

    for (final Dhikr dhikr in vocalised) {
      final String folded = ArabicText.simplify(dhikr.textArabic);
      expect(
        folded,
        isNotEmpty,
        reason: 'dhikr ${dhikr.ref.canonical} folded away',
      );
      // Folding is idempotent, which is what lets the query be folded with
      // the same function as the text.
      expect(ArabicText.simplify(folded), folded);
    }
  });

  test('every dhikr of the adhkar collections cites a source', () async {
    final CollectionRepository repo = DriftCollectionRepository(
      content: content,
      user: user,
    );

    for (final int id in <int>[3, 4]) {
      final ResolvedCollection resolved = await repo.resolve(
        BuiltinCollectionId(id),
      );
      for (final CollectionEntry entry in resolved.entries) {
        if (entry is! DhikrItem) continue;
        // Sourcing is copy: a reference you have to go looking for is a
        // reference nobody reads, so every one of these carries its own.
        expect(
          entry.source,
          isNotNull,
          reason:
              'dhikr ${entry.dhikr.ref.canonical} in collection $id '
              'has no source',
        );
      }
    }
  });
}
