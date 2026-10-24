import 'package:flutter/material.dart';
import 'config/theme.dart';
import 'screens/home_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
///import 'screens/explore_screen.dart';
///import 'screens/profile_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Reemplaza con tus datos reales de Supabase
  await Supabase.initialize(
    url: 'https://vnaqxccycbgyaorrmxkd.supabase.co',
    publishableKey: 'sb_publishable_ikohYYo76Lno1g7fZkt64Q_vb-3P-CH',
  );

  runApp(const MyApp());
}


/// Clase principal de la aplicación
class MyApp extends StatelessWidget {
  const MyApp({Key? key1}) : super(key: key1);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mi Aplicación Flutter',
      // Usar tema Material 3 moderno
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system, // Seguir configuración del sistema
      home: const MainNavigationScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}

/// Pantalla principal que gestiona la navegación con IndexedStack
/// Mantiene el estado de todas las pestañas sin reconstruirlas
class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({Key? key1}) : super(key: key1);

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  // Variable para mantener el índice de la pestaña activa
  int _selectedIndex = 0;

  // Lista de pantallas para cada pestaña
  // Se mantienen en memoria para preservar su estado
  static const List<Widget> _screens = <Widget>[
    HomeScreen(),
///    ExploreScreen(),
///    ProfileScreen(),
  ];

  /// Método callback cuando se toca una pestaña de navegación
  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack mantiene todas las pantallas en la jerarquía de widgets
      // Solo muestra la que corresponde al índice seleccionado
      // Ventaja: conserva el estado y no reconstruye las pantallas
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      // Barra de navegación inferior con Material 3 (NavigationBar)
      bottomNavigationBar: NavigationBar(
        // Índice actualmente seleccionado
        selectedIndex: _selectedIndex,
        // Callback cuando se selecciona un destino
        onDestinationSelected: _onItemTapped,
        // Altura de la barra
        height: 80,
        // Mantener posiciones de icono y etiqueta juntos
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        // Destinos (pestañas) de navegación
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Inicio',
            tooltip: 'Pantalla de inicio',
          ),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore),
            label: 'Explorar',
            tooltip: 'Explorar contenido',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Perfil',
            tooltip: 'Mi perfil',
          ),
        ],
      ),
    );
  }
}
