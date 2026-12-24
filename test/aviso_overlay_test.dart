import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_application_1/main.dart';
import 'package:flutter_application_1/reposo.dart';
import 'package:flutter_application_1/screens/rooms.dart';

void main() {
  testWidgets('el aviso queda sobre una habitación abierta por Navigator.push',
      (tester) async {
    final home = HaHome(
      const ['http://homeassistant.local:8123'],
      'token-prueba',
      clienteHttp: MockClient((peticion) async {
        if (peticion.method == 'POST') return http.Response('{}', 500);
        if (peticion.url.path == '/api/states/light.techo') {
          return http.Response(
            '{"entity_id":"light.techo","state":"off","attributes":{"friendly_name":"Techo"}}',
            200,
          );
        }
        return http.Response('[]', 200);
      }),
      timeoutEstado: const Duration(milliseconds: 20),
    );
    const techo = HaEntity(
      'light.techo',
      'off',
      {'friendly_name': 'Techo'},
    );
    home.entities[techo.id] = techo;
    Reposo.i.detener();
    addTearDown(() {
      Reposo.i.detener();
      home.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => CapaGlobalAure(
          child: child ?? const SizedBox.shrink(),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const Key('abrir-habitacion'),
              onPressed: () => abrirHabitacion(
                context,
                home,
                const Habitacion('dormitorio', 'Dormitorio', [techo]),
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    Reposo.i.home = home;
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const Key('abrir-habitacion')));
    await tester.pumpAndSettle();
    expect(find.byType(RoomPage), findsOneWidget);

    await home.service('light', 'turn_on', {'entity_id': techo.id});
    await tester.pump();

    expect(
      find.text('No he podido encender "Techo". Inténtalo otra vez.'),
      findsOneWidget,
    );

    await tester.pump(const Duration(seconds: 7));
    expect(
      find.text('No he podido encender "Techo". Inténtalo otra vez.'),
      findsNothing,
    );
  });
}
