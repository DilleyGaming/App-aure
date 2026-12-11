import 'package:flutter/material.dart';

import '../ha/ha_home.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/hoja.dart';

/// La lista de la compra de la casa: lo que se añade por voz ("añade leche") aparece aquí,
/// para ir tachando en el súper. Es la misma para toda la familia.
class ListaCompra {
  ListaCompra._();

  static const entidad = 'todo.lista_de_la_compra';
}

class _Producto {
  const _Producto(this.uid, this.nombre, this.hecho);

  final String uid;
  final String nombre;
  final bool hecho;
}

Future<void> abrirListaCompra(BuildContext context, HaHome home) {
  return abrirHoja<void>(context, builder: (_) => _VistaCompra(home: home));
}

class _VistaCompra extends StatefulWidget {
  const _VistaCompra({required this.home});

  final HaHome home;

  @override
  State<_VistaCompra> createState() => _VistaCompraState();
}

class _VistaCompraState extends State<_VistaCompra> {
  final _nuevo = TextEditingController();
  List<_Producto> _productos = [];
  bool _cargando = true;
  String? _estadoVisto;

  @override
  void initState() {
    super.initState();
    widget.home.addListener(_alCambiar);
    _cargar();
  }

  @override
  void dispose() {
    widget.home.removeListener(_alCambiar);
    _nuevo.dispose();
    super.dispose();
  }

  /// Si alguien de la casa añade algo (por voz o desde otro móvil), se recarga.
  void _alCambiar() {
    final estado = widget.home.entities[ListaCompra.entidad]?.state;
    if (estado != _estadoVisto) _cargar();
  }

  Future<void> _cargar() async {
    _estadoVisto = widget.home.entities[ListaCompra.entidad]?.state;
    final r = await widget.home.pedirWs({'type': 'todo/item/list', 'entity_id': ListaCompra.entidad});
    if (!mounted) return;
    final items = r is Map ? (r['items'] as List? ?? const []) : const [];
    setState(() {
      _cargando = false;
      _productos = [
        for (final x in items)
          if (x is Map)
            _Producto(x['uid']?.toString() ?? '', x['summary']?.toString() ?? '', x['status'] == 'completed'),
      ]..sort((a, b) => (a.hecho ? 1 : 0).compareTo(b.hecho ? 1 : 0));
    });
  }

  Future<void> _anadir() async {
    final texto = _nuevo.text.trim();
    if (texto.isEmpty) return;
    _nuevo.clear();
    Tacto.toque();
    // Varios a la vez: "leche, pan y huevos".
    final cosas = texto.split(RegExp(r'\s*,\s*|\s+y\s+')).where((c) => c.trim().isNotEmpty);
    for (final c in cosas) {
      await widget.home.service('todo', 'add_item', {'entity_id': ListaCompra.entidad, 'item': _mayuscula(c.trim())});
    }
    await _cargar();
  }

  static String _mayuscula(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  Future<void> _tachar(_Producto p) async {
    Tacto.toque();
    setState(() {
      _productos = [
        for (final x in _productos) x.uid == p.uid ? _Producto(x.uid, x.nombre, !x.hecho) : x,
      ];
    });
    await widget.home.service('todo', 'update_item', {
      'entity_id': ListaCompra.entidad,
      'item': p.uid,
      'status': p.hecho ? 'needs_action' : 'completed',
    });
  }

  Future<void> _borrar(_Producto p) async {
    setState(() => _productos = _productos.where((x) => x.uid != p.uid).toList());
    await widget.home.service('todo', 'remove_item', {'entity_id': ListaCompra.entidad, 'item': p.uid});
  }

  Future<void> _limpiar() async {
    Tacto.confirmar();
    await widget.home.service('todo', 'remove_completed_items', {'entity_id': ListaCompra.entidad});
    await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final hechos = _productos.where((p) => p.hecho).length;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AsaHoja(),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: Text(t('compra.titulo'), style: serif(26))),
              if (hechos > 0)
                TextButton(
                  onPressed: _limpiar,
                  child: Text(t('compra.limpiar'), style: sans(14, color: AureColors.doradoClaro)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(t('compra.ayuda'), style: sans(13, color: AureColors.gris)),
          const SizedBox(height: 14),
          Flexible(
            child: _cargando
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator(color: AureColors.dorado)),
                  )
                : _productos.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(t('compra.vacia'), textAlign: TextAlign.center, style: sans(15, color: AureColors.gris)),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final p in _productos)
                            Dismissible(
                              key: ValueKey(p.uid),
                              direction: DismissDirection.endToStart,
                              onDismissed: (_) => _borrar(p),
                              background: Container(
                                alignment: AlignmentDirectional.centerEnd,
                                padding: const EdgeInsets.symmetric(horizontal: 20),
                                child: const Icon(Icons.delete_outline, color: AureColors.gris),
                              ),
                              child: Pressable(
                                label: p.nombre,
                                onTap: () => _tachar(p),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                  decoration: aureCard(radius: 16),
                                  child: Row(
                                    children: [
                                      Icon(
                                        p.hecho ? Icons.check_circle : Icons.radio_button_unchecked,
                                        color: p.hecho ? AureColors.dorado : AureColors.grisOscuro,
                                        size: 22,
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          p.nombre,
                                          style: sans(16, color: p.hecho ? AureColors.gris : AureColors.crema).copyWith(
                                            decoration: p.hecho ? TextDecoration.lineThrough : null,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nuevo,
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _anadir(),
                  style: sans(16),
                  decoration: InputDecoration(
                    hintText: t('compra.hint'),
                    hintStyle: sans(16, color: AureColors.grisOscuro),
                    filled: true,
                    fillColor: AureColors.panel,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(30),
                      borderSide: const BorderSide(color: AureColors.linea),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(30),
                      borderSide: const BorderSide(color: AureColors.dorado),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Pressable(
                label: t('compra.anadir'),
                onTap: _anadir,
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: AureColors.dorado),
                  child: const Icon(Icons.add, color: AureColors.negro),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
