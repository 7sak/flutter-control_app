import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../screens/home_screen.dart';
import '../screens/inventory_screen.dart';
import '../screens/login_screen.dart';
import '../screens/pos_screen.dart';
import '../screens/finance_screen.dart';

/// Pantalla principal con navegación inferior (NavigationBar, Material 3).
///
/// - Si no existe sesión activa, redirige a [LoginScreen].
/// - Al iniciar, consulta el `role` del usuario en `profiles`.
/// - Rol `admin`: 4 pestañas (Inicio, Inventario, Caja / POS, Finanzas).
/// - Rol `worker` (o cualquier otro/error): 3 pestañas (sin Finanzas).
/// - Expone un callback a `HomeScreen` para navegar a otras pestañas
///   desde los accesos directos del dashboard.
class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  /// Índice de la pestaña activa.
  int _selectedIndex = 0;

  /// Rol del usuario actual. Por seguridad asume `'worker'`
  /// mientras se resuelve la consulta o si hay error.
  String _role = 'worker';

  @override
  void initState() {
    super.initState();
    _loadUserRole();
  }

  /// Consulta la columna `role` en `profiles` para el usuario autenticado.
  /// No lanza excepciones: ante cualquier fallo mantiene `'worker'`.
  Future<void> _loadUserRole() async {
    try {
      final String? userId =
          Supabase.instance.client.auth.currentUser?.id;

      if (userId == null) {
        if (mounted) {
          setState(() => _role = 'worker');
        }
        return;
      }

      final Map<String, dynamic>? data =
          await Supabase.instance.client
              .from('profiles')
              .select('role')
              .eq('id', userId)
              .maybeSingle();

      final String resolved =
          (data?['role'] as String?)?.toLowerCase() ?? 'worker';

      if (!mounted) return;
      setState(() {
        _role = resolved == 'admin' ? 'admin' : 'worker';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _role = 'worker');
    }
  }

  /// `true` si el usuario puede ver la pestaña de Finanzas.
  bool get _isAdmin => _role == 'admin';

  /// Callback expuesto a las pantallas hijas (usado por `HomeScreen`
  /// para los accesos directos del dashboard).
  /// Clampea el índice al rango válido según el rol actual.
  void _navigateToTab(int index) {
    if (!mounted) return;
    final int maxIndex = _isAdmin ? 3 : 2;
    final int safe = index < 0
        ? 0
        : (index > maxIndex ? maxIndex : index);
    if (safe == _selectedIndex) return;
    setState(() => _selectedIndex = safe);
  }

  /// Lista de pantallas según el rol.
  /// Se construye dinámicamente para que `IndexedStack` y `NavigationBar`
  /// mantengan SIEMPRE la misma longitud (evita `RangeError`).
  List<Widget> get _screens {
    final List<Widget> base = <Widget>[
      HomeScreen(onNavigateToTab: _navigateToTab),
      const InventoryScreen(),
      const PosScreen(),
    ];
    if (_isAdmin) {
      base.add(const FinanceScreen());
    }
    return base;
  }

  /// Destinos de la barra inferior según el rol.
  List<NavigationDestination> get _destinations {
    final List<NavigationDestination> base = <NavigationDestination>[
      const NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: 'Inicio',
        tooltip: 'Pantalla de inicio',
      ),
      const NavigationDestination(
        icon: Icon(Icons.inventory_2_outlined),
        selectedIcon: Icon(Icons.inventory_2),
        label: 'Inventario',
        tooltip: 'Administrar inventario',
      ),
      const NavigationDestination(
        icon: Icon(Icons.point_of_sale_outlined),
        selectedIcon: Icon(Icons.point_of_sale),
        label: 'Caja',
        tooltip: 'Caja / POS',
      ),
    ];
    if (_isAdmin) {
      base.add(
        const NavigationDestination(
          icon: Icon(Icons.bar_chart_outlined),
          selectedIcon: Icon(Icons.bar_chart),
          label: 'Finanzas',
          tooltip: 'Panel financiero',
        ),
      );
    }
    return base;
  }

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    // Guardia de sesión: sin sesión no se muestra la navegación.
    final Session? session =
        Supabase.instance.client.auth.currentSession;
    if (session == null) {
      return const LoginScreen();
    }

    final List<Widget> screens = _screens;
    final List<NavigationDestination> destinations = _destinations;

    // Índice seguro: si el rol cambia (admin -> worker) y el índice
    // actual ya no existe en `screens`, caemos a 0.
    final int safeIndex =
        _selectedIndex >= screens.length ? 0 : _selectedIndex;

    return Scaffold(
      body: IndexedStack(
        index: safeIndex,
        children: screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIndex,
        onDestinationSelected: _onItemTapped,
        height: 80,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: destinations,
      ),
    );
  }
}