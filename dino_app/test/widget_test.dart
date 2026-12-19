import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:dino_app/app.dart';
import 'package:dino_app/data/strata_services.dart';
import 'package:dino_app/widgets/strata_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  tearDown(StrataServices.resetForTest);

  testWidgets('Onboarding shows Deep Time branding and Get Started', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(
      () => StrataServices.init(initializeFirebase: () async => false),
    );
    await tester.pumpWidget(StrataApp());
    await tester.pump();

    expect(
      find.descendant(
        of: find.byType(StrataLogo),
        matching: find.text('Deep Time'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Read the record'), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
  });
}
