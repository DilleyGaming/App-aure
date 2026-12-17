import 'package:flutter_application_1/ha/ha_home.dart';
import 'package:flutter_application_1/permisos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PermisosStore.pedirConexion', () {
    late _HaHomeFalso home;
    late PermisosStore store;

    setUp(() async {
      home = _HaHomeFalso('Dani');
      store = PermisosStore();
      await store.conectar(home);
    });

    tearDown(() {
      store.desconectar();
      home.dispose();
    });

    test('correlaciona persona y servicio antes de completar', () async {
      final futuro = store.pedirConexion('Spotify');
      var completado = false;
      futuro.then((_) => completado = true);

      home.emitir('aure_conectar_servicio', {
        'id': 'sin-persona',
        'servicio': 'Spotify',
        'url': 'https://accounts.spotify.com/authorize?client_id=x',
      });
      home.emitir('aure_conectar_servicio', {
        'id': 'otra-persona',
        'persona': 'Ana',
        'servicio': 'Spotify',
        'url': 'https://accounts.spotify.com/authorize?client_id=x',
      });
      home.emitir('aure_conectar_servicio', {
        'id': 'otro-servicio',
        'persona': 'Dani',
        'servicio': 'Cabify',
        'url': 'https://cabify.com/oauth',
      });
      await Future<void>.delayed(Duration.zero);
      expect(completado, isFalse);

      home.emitir('aure_conectar_servicio', {
        'id': 'spotify-dani',
        'persona': 'dani',
        'servicio': 'Spotify',
        'url': 'https://accounts.spotify.com/authorize?client_id=x',
      });

      final conexion = await futuro;
      expect(conexion.id, 'spotify-dani');
      expect(home.eventos.single.$1, 'aure_pedir_conexion');
      expect(
          home.eventos.single.$2, {'persona': 'Dani', 'servicio': 'Spotify'});
    });

    test('informa timeout y permite volver a pedir el servicio', () async {
      await expectLater(
        store.pedirConexion('Spotify', espera: const Duration(milliseconds: 5)),
        throwsA(isA<ConexionTiempoAgotado>()),
      );

      final segundo = store.pedirConexion('Spotify');
      home.emitir('aure_conectar_servicio', {
        'id': 'segundo',
        'persona': 'Dani',
        'servicio': 'Spotify',
        'url': 'https://accounts.spotify.com/authorize',
      });
      expect((await segundo).id, 'segundo');
      expect(home.eventos, hasLength(2));
    });

    test('rechaza URL Spotify ajena aunque use HTTPS', () async {
      final futuro = store.pedirConexion('Spotify');
      home.emitir('aure_conectar_servicio', {
        'id': 'maliciosa',
        'persona': 'Dani',
        'servicio': 'Spotify',
        'url': 'https://evil.example/authorize',
      });

      await expectLater(futuro, throwsA(isA<ConexionUrlInvalida>()));
      expect(store.conexiones, isEmpty);
    });

    test('desconectar limpia y termina las esperas activas', () async {
      final futuro = store.pedirConexion('Spotify');
      store.desconectar();
      await expectLater(futuro, throwsA(isA<ConexionNoDisponible>()));
    });
  });

  test('Conexion solo acepta OAuth oficial de Spotify', () {
    expect(
      Conexion(
        id: 'ok',
        servicio: 'Spotify',
        url: 'https://accounts.spotify.com/authorize?scope=user-read',
      ).uriSegura,
      isNotNull,
    );
    expect(
      Conexion(
              id: 'http',
              servicio: 'Spotify',
              url: 'http://accounts.spotify.com/authorize')
          .uriSegura,
      isNull,
    );
    expect(
      Conexion(
              id: 'host',
              servicio: 'Spotify',
              url: 'https://accounts.spotify.com.evil.test/')
          .uriSegura,
      isNull,
    );
  });
}

class _HaHomeFalso extends HaHome {
  _HaHomeFalso(String persona) : super(const [], 'token') {
    usuarioNombre = persona;
    status = HaStatus.connected;
  }

  void Function(String, Map<String, dynamic>)? _oyente;
  final eventos = <(String, Map<String, dynamic>)>[];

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
  void lanzarEvento(String tipo, Map<String, dynamic> datos) {
    eventos.add((tipo, Map<String, dynamic>.from(datos)));
  }

  void emitir(String tipo, Map<String, dynamic> datos) =>
      _oyente?.call(tipo, datos);
}
