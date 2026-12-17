import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_application_1/screens/rooms.dart';

void main() {
  testWidgets('crear estancia solo aparece para is_owner', (tester) async {
    final home = HaHome(['https://casa.example'], 'token')
      ..areas = const [HaArea('salon', 'Salón')];

    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: RoomsTab(home: home))));
    expect(find.byKey(const ValueKey('crear-estancia')), findsNothing);

    home.esPropietario = true;
    home.notifyListeners();
    await tester.pump();
    expect(find.byKey(const ValueKey('crear-estancia')), findsOneWidget);

    home.dispose();
  });

  test('las estancias vacías siguen visibles para poder administrarlas', () {
    final home = HaHome(['https://casa.example'], 'token')
      ..areas = const [HaArea('terraza', 'Terraza')];
    final rooms = habitacionesDe(home);
    expect(rooms, hasLength(1));
    expect(rooms.single.nombre, 'Terraza');
    expect(rooms.single.aparatos, isEmpty);
    home.dispose();
  });
}
