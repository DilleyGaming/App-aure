import 'package:flutter/material.dart';
import 'package:flutter_application_1/i18n.dart';
import 'package:flutter_application_1/screens/connect.dart';
import 'package:flutter_application_1/sesion.dart';
import 'package:flutter_application_1/theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('HTTP exterior no Tailscale se señala en su campo y no conecta', (tester) async {
    var llamadas = 0;
    await tester.pumpWidget(MaterialApp(
      theme: aureTheme(),
      home: ConnectScreen(
        urlInicial: 'http://192.168.1.20:8123',
        urlFueraInicial: 'http://casa.example.com:8123',
        alConectar: (DatosConexion _) async {
          llamadas++;
          return null;
        },
      ),
    ));

    final boton = find.text(t('conectar.boton'));
    await tester.ensureVisible(boton);
    await tester.pump();
    await tester.tap(boton);
    await tester.pump();

    expect(llamadas, 0);
    expect(find.text(t('conectar.fueraInsegura')), findsOneWidget);
    final campo = tester.widget<TextField>(find.widgetWithText(TextField, t('conectar.fuera')));
    expect(campo.decoration?.errorText, t('conectar.fueraInsegura'));
  });

  testWidgets('HTTP exterior Tailscale conserva el flujo de conexión', (tester) async {
    DatosConexion? recibidos;
    await tester.pumpWidget(MaterialApp(
      theme: aureTheme(),
      home: ConnectScreen(
        urlInicial: 'http://192.168.1.20:8123',
        urlFueraInicial: 'http://100.64.0.1:8123',
        alConectar: (datos) async {
          recibidos = datos;
          return null;
        },
      ),
    ));

    final boton = find.text(t('conectar.boton'));
    await tester.ensureVisible(boton);
    await tester.pump();
    await tester.tap(boton);
    await tester.pump();

    expect(recibidos?.fuera, 'http://100.64.0.1:8123');
    expect(find.text(t('conectar.fueraInsegura')), findsNothing);
  });
}