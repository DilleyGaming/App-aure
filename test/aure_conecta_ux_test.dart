import 'package:flutter/material.dart';
import 'package:flutter_application_1/conecta/catalogo_cache.dart';
import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_application_1/i18n.dart';
import 'package:flutter_application_1/permisos.dart';
import 'package:flutter_application_1/screens/aure_conecta.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'Spotify ofrecido y desconectado muestra conexión real, no solicitud',
      (tester) async {
    final home = _HaHomeEventos('Dani');
    final store = PermisosStore.i;
    store.desconectar();
    store.catalogoConecta = ValidadorCatalogoConecta.validar({
      'version': 2,
      'servicios': [
        {
          'id': 'spotify',
          'nombre': 'Spotify',
          'estado': 'desconectado',
          'categoria': 'musica',
          'metodos': ['oauth'],
          'capacidades': ['conecta.cap.musica', 'conecta.cap.cuenta'],
        },
      ],
    });
    store.servicios = {'Spotify': 'desconectado'};
    addTearDown(() {
      store.servicios = null;
      store.catalogoConecta = null;
      home.dispose();
    });

    await tester.pumpWidget(MaterialApp(home: AureConectaScreen(home: home)));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Spotify'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();

    expect(find.text('No conectado'), findsOneWidget);
    await tester.tap(find.text('Spotify'));
    await tester.pump(const Duration(milliseconds: 500));

    final detalle = find.byType(BottomSheet);
    expect(find.text('Conectar Spotify'), findsOneWidget);
    expect(
      find.descendant(of: detalle, matching: find.text('Solicitar esta integración')),
      findsNothing,
    );
    expect(
      find.descendant(of: detalle, matching: find.text('Compatibilidad por preparar')),
      findsNothing,
    );
  });

  test('mensajes críticos existen en español, inglés y árabe', () {
    final anterior = I18n.i.idioma;
    addTearDown(() => I18n.i.idioma = anterior);

    final casos = <Idioma, List<String>>{
      Idioma.es: [
        'No conectado',
        '1 control disponible',
        'Solicitud enviada para revisión. Aún no está conectado.'
      ],
      Idioma.en: [
        'Not connected',
        '1 control available',
        'Request sent for review. It is not connected yet.'
      ],
      Idioma.ar: [
        'غير متصل بالحساب',
        'عنصر تحكم واحد متاح',
        'أُرسل الطلب للمراجعة. لم يتم الاتصال بعد.'
      ],
    };
    for (final caso in casos.entries) {
      I18n.i.idioma = caso.key;
      expect(t('conecta.estado.noConectado'), caso.value[0]);
      expect(t('conecta.casaResumenUno', {'h': '2'}), contains(caso.value[1]));
      expect(t('conecta.solicitudEnviada'), caso.value[2]);
      expect(t('conecta.solicitudPendiente'), isNot(contains('Auré Hub')));
    }
  });
}

class _HaHomeEventos extends HaHome {
  _HaHomeEventos(String persona) : super(const [], 'token') {
    usuarioNombre = persona;
    status = HaStatus.connected;
    esAdmin = false;
  }

  void Function(String, Map<String, dynamic>)? _oyente;

  @override
  void escucharEventos(
      void Function(String tipo, Map<String, dynamic> datos) oyente) {
    _oyente = oyente;
  }

  @override
  void dejarDeEscucharEventos(
      void Function(String tipo, Map<String, dynamic> datos) oyente) {
    if (_oyente == oyente) _oyente = null;
  }

  @override
  void lanzarEvento(String tipo, Map<String, dynamic> datos) {}

  void emitir(String tipo, Map<String, dynamic> datos) =>
      _oyente?.call(tipo, datos);
}
