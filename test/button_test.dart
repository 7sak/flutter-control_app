import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class GreetingWidget extends StatefulWidget {
  const GreetingWidget({super.key});

  @override
  State<GreetingWidget> createState() => _GreetingWidgetState();
}

class _GreetingWidgetState extends State<GreetingWidget> {
  bool _showGreeting = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ElevatedButton(
          onPressed: () {
            setState(() {
              _showGreeting = true;
            });
          },
          child: const Text('Saludar'),
        ),
        if (_showGreeting) const Text('Hola, mundo'),
      ],
    );
  }
}

void main() {
  testWidgets('Muestra el saludo al tocar el botón', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: GreetingWidget())),
    );

    expect(find.text('Hola, mundo'), findsNothing);

    await tester.tap(find.text('Saludar'));
    await tester.pump();

    expect(find.text('Hola, mundo'), findsOneWidget);
  });
}
