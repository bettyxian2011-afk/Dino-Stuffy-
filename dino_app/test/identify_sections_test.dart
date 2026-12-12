import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dino_app/data/catalog/id_catalog.dart';
import 'package:dino_app/data/repositories/gemini_identify_repository.dart';
import 'package:dino_app/data/repositories/identify_repository.dart';
import 'package:dino_app/data/repositories/section_identifiers.dart';
import 'package:dino_app/data/repositories/taxon_repository.dart';
import 'package:dino_app/data/services/footprint_outline.dart';
import 'package:dino_app/data/services/gemini_vision_service.dart';
import 'package:dino_app/data/services/section_vision.dart';
import 'package:dino_app/models/captured_specimen.dart';
import 'package:dino_app/models/id_result.dart';
import 'package:dino_app/models/identify_section.dart';
import 'package:dino_app/models/pbdb_taxon.dart';
import 'package:dino_app/screens/id_result/id_result_screen.dart';
import 'package:dino_app/screens/identify/footprint_trace_screen.dart';
import 'package:dino_app/screens/identify/identify_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// Answers every request with [reply] and records what was asked.
class _ScriptedVision extends GeminiVisionService {
  _ScriptedVision(this.reply) : super(apiKey: 'test-not-for-network');

  final String reply;
  final prompts = <String>[];
  List<(Uint8List, String)> images = const [];

  @override
  Future<String> generateJson({
    required String prompt,
    required Map<String, dynamic> schema,
    required List<(Uint8List, String)> images,
  }) async {
    prompts.add(prompt);
    this.images = images;
    return reply;
  }
}

class _NoTaxa implements TaxonRepository {
  @override
  Future<PbdbTaxon?> findTaxon(String name) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingRepository implements IdentifyRepository {
  _RecordingRepository(this.results);

  final Map<IdentifySection, IdResult> results;
  final sections = <IdentifySection>[];

  @override
  Future<IdResult> getMockResult(String imageId) => throw UnimplementedError();

  @override
  Future<IdResult> identify(
    Uint8List bytes, {
    String? userNotes,
    IdentifySection section = IdentifySection.fossil,
    List<Offset>? outline,
  }) async {
    sections.add(section);
    return results[section]!;
  }
}

Uint8List _photo({int width = 200, int height = 100}) =>
    img.encodeJpg(img.Image(width: width, height: height));

(SectionedIdentifyRepository, _ScriptedVision) _repo(String reply) {
  final vision = _ScriptedVision(reply);
  return (
    SectionedIdentifyRepository(
      fossil: GeminiIdentifyRepository(
        vision: vision,
        taxonRepository: _NoTaxa(),
        catalog: IdCatalog(const {}),
      ),
      vision: SectionVision(vision),
    ),
    vision,
  );
}

const _triangle = [Offset(0.5, 0.2), Offset(0.7, 0.8), Offset(0.3, 0.8)];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('SectionedIdentifyRepository', () {
    test('rock answers with a rock type and no genus', () async {
      final (repo, vision) = _repo(
        '{"fit":"match","answers":[{"label":"shale","confidence":71}],'
        '"reason":"Thin flat layers."}',
      );
      final result = await repo.identify(
        _photo(),
        section: IdentifySection.rock,
      );
      expect(result.title, 'Shale');
      expect(result.section, IdentifySection.rock);
      expect(result.candidates, isEmpty);
      expect(vision.prompts.single, contains('shows a rock'));
    });

    test('shark tooth answers with named shark genera', () async {
      final (repo, vision) = _repo(
        '{"fit":"match","answers":[{"label":"Isurus","confidence":20},'
        '{"label":"Hemipristis","confidence":80}],"reason":"Strong serrations."}',
      );
      final result = await repo.identify(
        _photo(),
        section: IdentifySection.sharkTooth,
      );
      expect(result.bestMatch.genus, 'Hemipristis');
      expect(result.bestMatch.commonGroup, 'Snaggletooth shark');
      expect(result.bestMatch.family, 'Hemigaleidae');
      expect(result.section, IdentifySection.sharkTooth);
      expect(vision.prompts.single, contains('shows a shark tooth'));
    });

    test(
      'footprint sends the photo with the outline and a silhouette',
      () async {
        final (repo, vision) = _repo(
          '{"fit":"match","answers":[{"label":"theropod","confidence":64}],'
          '"reason":"Three narrow toes."}',
        );
        final result = await repo.identify(
          _photo(),
          section: IdentifySection.footprint,
          outline: _triangle,
        );
        expect(result.title, contains('theropod'));
        expect(result.candidates, isEmpty);
        expect(vision.images.map((i) => i.$2), ['image/jpeg', 'image/png']);
      },
    );

    test(
      'footprint without an outline is refused before any request',
      () async {
        final (repo, vision) = _repo('{}');
        await expectLater(
          repo.identify(_photo(), section: IdentifySection.footprint),
          throwsArgumentError,
        );
        expect(vision.prompts, isEmpty);
      },
    );

    test('a mismatch suggests a section but does not run it', () async {
      final (repo, vision) = _repo(
        '{"fit":"mismatch","answers":[],"reason":"This is a shell.",'
        '"suggestedSection":"fossil"}',
      );
      final result = await repo.identify(
        _photo(),
        section: IdentifySection.sharkTooth,
      );
      expect(result.title, 'May not be a shark tooth');
      expect(result.suggestedSection, IdentifySection.fossil);
      expect(vision.prompts, hasLength(1));
    });
  });

  test('labels outside the section are never shown as an answer', () {
    final result = SectionVision.parseResult(
      '{"fit":"match","answers":[{"label":"Otodus","confidence":99}],"reason":""}',
      section: IdentifySection.rock,
      allowed: const ['shale'],
    );
    expect(result.fit, SectionFit.uncertain);
    expect(result.labels, isEmpty);
  });

  group('traced outlines', () {
    String reply(Iterable<(int, int)> points, {bool found = true}) =>
        '{"found":$found,"points":['
        '${points.map((p) => '{"x":${p.$1},"y":${p.$2}}').join(',')}]}';
    final circle = [
      for (var i = 0; i < 100; i++)
        (
          (500 + 300 * math.cos(i * math.pi / 50)).round(),
          (500 + 300 * math.sin(i * math.pi / 50)).round(),
        ),
    ];

    test('are cut to a few points, in order, even when scrambled', () {
      final outline = SectionVision.parseOutline(
        reply([...circle]..shuffle(math.Random(1))),
      )!;
      expect(outline.length, lessThanOrEqualTo(24));
      final turns = [
        for (final p in outline) (p - const Offset(0.5, 0.5)).direction,
      ];
      expect(turns, [...turns]..sort());
    });

    test('drop points inside the print', () {
      final outline = SectionVision.parseOutline(
        reply([...circle, (510, 505), (480, 490)]),
      )!;
      for (final p in outline) {
        expect((p - const Offset(0.5, 0.5)).distance, closeTo(0.3, 0.01));
      }
    });

    test('are refused when missing or too crude', () {
      expect(SectionVision.parseOutline(reply(circle, found: false)), isNull);
      expect(SectionVision.parseOutline(reply(circle.take(3))), isNull);
    });
  });

  test('silhouette is a black shape on white with true proportions', () {
    // Square in fractions, but twice as wide as tall in a 2:1 photo.
    const square = [
      Offset(0.4, 0.4),
      Offset(0.6, 0.4),
      Offset(0.6, 0.6),
      Offset(0.4, 0.6),
    ];
    final image = img.decodePng(
      FootprintOutline.silhouette(square, aspectRatio: 2),
    )!;
    expect((image.width, image.height), (100, 100));
    expect(image.getPixel(50, 50).r, 0);
    expect(image.getPixel(10, 50).r, 0);
    expect(image.getPixel(50, 10).r, 255);
  });

  test('demo mode does not pass off a sample fossil as a footprint', () async {
    final result = await MockIdentifyRepository().identify(
      _photo(),
      section: IdentifySection.footprint,
    );
    expect(result.candidates, isEmpty);
    expect(result.title, 'Not available');
  });

  testWidgets('camera screen offers the four sections on a short phone', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: IdentifyScreen()));
    expect(find.text('Identify fossil'), findsOneWidget);

    for (final section in IdentifySection.values) {
      await tester.tap(find.text(section.label));
      await tester.pump();
      expect(
        find.text('Identify ${section.label.toLowerCase()}'),
        findsOneWidget,
      );
      expect(find.text(section.tip), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('result screen switches section only when asked', (tester) async {
    IdResult result(IdentifySection section, String title) => IdResult(
      id: section.name,
      specimenImage: 'assets/images/fossil_ammonite.png',
      confidenceLabel: 'NO MATCH',
      matchLabel: 'match',
      title: title,
      tip: 'tip',
      taxonomy: const [],
      candidates: const [],
      facts: const [],
      section: section,
      suggestedSection: section == IdentifySection.sharkTooth
          ? IdentifySection.rock
          : null,
    );
    final repo = _RecordingRepository({
      IdentifySection.sharkTooth: result(
        IdentifySection.sharkTooth,
        'May not be a shark tooth',
      ),
      IdentifySection.rock: result(IdentifySection.rock, 'Chert'),
    });
    await tester.pumpWidget(
      MaterialApp(
        home: IdResultScreen(
          captured: CapturedSpecimen(
            bytes: _photo(),
            section: IdentifySection.sharkTooth,
          ),
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('May not be a shark tooth'), findsOneWidget);
    expect(repo.sections, [IdentifySection.sharkTooth]);

    await tester.ensureVisible(find.text('Rock'));
    await tester.tap(find.text('Rock'));
    await tester.pumpAndSettle();
    expect(find.text('Chert'), findsOneWidget);
    expect(repo.sections, [IdentifySection.sharkTooth, IdentifySection.rock]);
  });

  group('FootprintTraceScreen', () {
    Future<CapturedSpecimen> edit(
      WidgetTester tester,
      FootprintTracer tracer,
      Future<void> Function(Rect editor) act,
    ) async {
      CapturedSpecimen? sent;
      await tester.pumpWidget(
        MaterialApp(
          home: FootprintTraceScreen(
            captured: CapturedSpecimen(
              bytes: _photo(),
              section: IdentifySection.footprint,
            ),
            tracer: tracer,
            onIdentify: (specimen) => sent = specimen,
          ),
        ),
      );
      // The spinner never settles, so step through the trace.
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
      await act(tester.getRect(find.byKey(const Key('footprint-editor'))));
      await tester.tap(find.text('Identify footprint'));
      return sent!;
    }

    Offset at(Rect editor, Offset p) =>
        editor.topLeft + Offset(p.dx * editor.width, p.dy * editor.height);

    testWidgets('the edited outline is what gets sent', (tester) async {
      final sent = await edit(tester, (_) async => _triangle, (editor) async {
        await tester.dragFrom(
          at(editor, _triangle.first),
          Offset(0, -editor.height * 0.1),
        );
        await tester.pump(const Duration(milliseconds: 400));
      });
      expect(sent.section, IdentifySection.footprint);
      expect(sent.outline, hasLength(3));
      expect(sent.outline!.first.dy, closeTo(0.1, 0.02));
      expect(sent.outline![1], _triangle[1]);
    });

    testWidgets('tap adds a dot on the nearest edge, double tap removes it', (
      tester,
    ) async {
      const middleOfBase = Offset(0.5, 0.8);
      final added = await edit(tester, (_) async => _triangle, (editor) async {
        await tester.tapAt(at(editor, middleOfBase));
        await tester.pump(const Duration(milliseconds: 400));
      });
      expect(added.outline, hasLength(4));
      expect(added.outline![2].dx, closeTo(0.5, 0.01));

      await tester.pumpWidget(const SizedBox());
      final removed = await edit(tester, (_) async => _triangle, (
        editor,
      ) async {
        await tester.tapAt(at(editor, middleOfBase));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tapAt(at(editor, middleOfBase));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(at(editor, middleOfBase));
        await tester.pump(const Duration(milliseconds: 400));
      });
      expect(removed.outline, hasLength(3));
    });

    testWidgets('a failed trace leaves a starter shape to edit', (
      tester,
    ) async {
      final sent = await edit(
        tester,
        (_) async => throw GeminiVisionException('offline'),
        (_) async {
          expect(
            find.textContaining('not available right now'),
            findsOneWidget,
          );
        },
      );
      expect(sent.outline, hasLength(FootprintOutline.starter.length));
    });

    testWidgets('a photo without a footprint says none was found', (
      tester,
    ) async {
      await edit(tester, (_) async => null, (_) async {
        expect(find.textContaining('No footprint was found'), findsOneWidget);
      });
    });

    test('the starter shape keeps its proportions on any photo', () {
      double shape(double aspect) {
        final p = FootprintOutline.starterFor(aspect);
        final width = (p[4].dx - p[12].dx) * aspect;
        return width / (p[8].dy - p[0].dy);
      }

      expect(shape(2), closeTo(shape(1), 1e-9));
      expect(shape(0.5), closeTo(shape(1), 1e-9));
    });
  });
}
