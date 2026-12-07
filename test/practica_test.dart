import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ejemplo 1: Lógica pura (unit test) - calcula subtotal con descuento.
double calcularTotalConDescuento({
  required double precioUnitario,
  required int cantidad,
  double porcentajeDescuento = 0,
}) {
  if (precioUnitario < 0 || cantidad < 0) {
    throw ArgumentError('Precio y cantidad no pueden ser negativos');
  }
  final subtotal = precioUnitario * cantidad;
  final descuento = subtotal * (porcentajeDescuento / 100);
  return subtotal - descuento;
}

/// Ejemplo 2: Widget de control de inventario (widget test).
class ControlStockWidget extends StatefulWidget {
  const ControlStockWidget({super.key, this.stockInicial = 5});

  final int stockInicial;

  @override
  State<ControlStockWidget> createState() => _ControlStockWidgetState();
}

class _ControlStockWidgetState extends State<ControlStockWidget> {
  late int _stock = widget.stockInicial;

  void _venderUno() {
    if (_stock > 0) {
      setState(() => _stock--);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Stock disponible: $_stock'),
        if (_stock == 0) const Text('Sin existencias'),
        const SizedBox(height: 8),
        ElevatedButton(
          onPressed: _stock > 0 ? _venderUno : null,
          child: const Text('Registrar venta'),
        ),
      ],
    );
  }
}

void main() {
  test('calcula total con descuento y bloquea valores negativos', () {
    expect(
      calcularTotalConDescuento(
        precioUnitario: 10.0,
        cantidad: 3,
        porcentajeDescuento: 10,
      ),
      27.0,
    );

    expect(
      () => calcularTotalConDescuento(precioUnitario: -1.0, cantidad: 1),
      throwsArgumentError,
    );
  });

  testWidgets('descuenta stock y muestra aviso al llegar a cero', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ControlStockWidget(stockInicial: 1)),
      ),
    );

    expect(find.text('Stock disponible: 1'), findsOneWidget);
    expect(find.text('Sin existencias'), findsNothing);

    await tester.tap(find.text('Registrar venta'));
    await tester.pump();

    expect(find.text('Stock disponible: 0'), findsOneWidget);
    expect(find.text('Sin existencias'), findsOneWidget);

    // Intento extra de venta: no debe bajar de 0.
    await tester.tap(find.text('Registrar venta'));
    await tester.pump();
    expect(find.text('Stock disponible: 0'), findsOneWidget);
  });
}
