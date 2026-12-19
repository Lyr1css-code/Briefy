import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lecture_tutor/main.dart';

void main() {
  testWidgets('App builds smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const LectureTutorApp());
    await tester.pump();
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
