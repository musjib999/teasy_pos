// Basic Flutter widget test.

import 'package:flutter_test/flutter_test.dart';

import 'package:teasy_pos/main.dart';

void main() {
  testWidgets('App shows Teasy POS title', (WidgetTester tester) async {
    await tester.pumpWidget(const TeasyPosApp());
    await tester.pump();
    expect(find.text('Teasy POS'), findsOneWidget);
  });
}
