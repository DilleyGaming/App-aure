import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('la base visual de Auré admite una pantalla Material', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('Auré'))),
      ),
    );

    expect(find.text('Auré'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
