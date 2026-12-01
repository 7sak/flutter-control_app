import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'login_screen.dart';

/// Primera pestaña — Pantalla de inicio.
///
/// Muestra la sesión activa (correo + rol desde `profiles`),
/// permite cerrar sesión con confirmación y conserva el estado
/// del contador de ejemplo para demostrar `IndexedStack`.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Variable para demostrar que el estado se mantiene
  int _contador = 0;

  // Datos de sesión / perfil
  String _email = '';
  String? _role; // 'admin' | 'worker' | null
  bool _isLoadingProfile = true;
  bool _isSigningOut = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  /// Carga el correo del usuario autenticado y consulta su rol en `profiles`.
  /// Ante cualquier error, deja `_role = null` (se mostrará "Sin rol").
  Future<void> _loadProfile() async {
    final User? user = Supabase.instance.client.auth.currentUser;

    // Correo inicial desde Auth (evita parpadeo mientras llega el profile)
    if (mounted) {
      setState(() {
        _email = user?.email ?? '';
      });
    }

    if (user == null) {
      if (!mounted) return;
      setState(() => _isLoadingProfile = false);
      return;
    }

    try {
      final Map<String, dynamic>? data = await Supabase.instance.client
          .from('profiles')
          .select('email, role')
          .eq('id', user.id)
          .maybeSingle();

      if (!mounted) return;
      setState(() {
        _role = (data?['role'] as String?)?.toLowerCase();
        final String? profileEmail = data?['email'] as String?;
        if (profileEmail != null && profileEmail.isNotEmpty) {
          _email = profileEmail;
        }
        _isLoadingProfile = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingProfile = false);
    }
  }

  /// Etiqueta legible del rol actual.
  String get _roleLabel {
    if (_isLoadingProfile) return 'Cargando...';
    if (_role == 'admin') return 'Administrador';
    if (_role == 'worker') return 'Operador';
    return 'Sin rol';
  }

  /// Muestra el diálogo de confirmación y, si el usuario acepta, cierra sesión.
  Future<void> _confirmSignOut() async {
    if (_isSigningOut) return;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Cerrar sesión'),
          content: const Text('¿Seguro que deseas cerrar sesión?'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sí, cerrar sesión'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;
    await _signOut();
  }

  /// Ejecuta `signOut` y navega limpio a `LoginScreen`.
  Future<void> _signOut() async {
    if (_isSigningOut) return;
    setState(() => _isSigningOut = true);

    try {
      await Supabase.instance.client.auth.signOut();

      if (!mounted) return;
      // Limpia toda la pila anterior para que no se pueda volver atrás.
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => const LoginScreen(),
        ),
        (Route<dynamic> route) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSigningOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error al cerrar sesión: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inicio'),
        elevation: 1,
        actions: <Widget>[
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: _isSigningOut ? null : _confirmSignOut,
            icon: _isSigningOut
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.logout),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // === Tarjeta de Sesión Activa ===
            _buildSessionCard(theme),
            const SizedBox(height: 16),

            // === Tarjeta de bienvenida (existente) ===
            Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(
                    colors: <Color>[
                      theme.colorScheme.primary,
                      theme.colorScheme.secondary,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '¡Bienvenido!',
                      style: theme.textTheme.displayLarge?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Esta es la pantalla de inicio de tu aplicación Flutter',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),

            // === Sección de funcionalidades (existente) ===
            Text(
              'Funcionalidades',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            _buildFeatureItem(
              icon: Icons.layers,
              title: 'Navegación modular',
              description: 'Estructura escalable y mantenible',
            ),
            _buildFeatureItem(
              icon: Icons.palette,
              title: 'Tema Material 3',
              description: 'Diseño moderno y soporte para modo oscuro',
            ),
            _buildFeatureItem(
              icon: Icons.dashboard,
              title: 'Gestión de estado',
              description: 'Las pantallas conservan su estado',
            ),
            const SizedBox(height: 24),

            // === Contador demo de persistencia (existente) ===
            Center(
              child: Column(
                children: <Widget>[
                  Text(
                    'Has tocado el botón:',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '$_contador veces',
                    style: theme.textTheme.displayLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () {
                      setState(() {
                        _contador++;
                      });
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Incrementar'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '(El estado persiste al cambiar de pestaña)',
                    style: theme.textTheme.bodyLarge,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Tarjeta con el correo, la etiqueta del rol y el botón de cerrar sesión.
  Widget _buildSessionCard(ThemeData theme) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 22,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Icon(
                    Icons.person,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Sesión activa',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _email.isEmpty ? 'Sin correo' : _email,
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildRoleChip(theme),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _isSigningOut ? null : _confirmSignOut,
                icon: _isSigningOut
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.logout),
                label: Text(
                  _isSigningOut ? 'Cerrando sesión...' : 'Cerrar Sesión',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Chip visual con el rol actual del usuario.
  Widget _buildRoleChip(ThemeData theme) {
    final bool isAdmin = _role == 'admin';

    final Color bg = _isLoadingProfile
        ? theme.colorScheme.surfaceContainerHighest
        : (isAdmin
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.secondaryContainer);

    final Color fg = _isLoadingProfile
        ? theme.colorScheme.onSurfaceVariant
        : (isAdmin
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.onSecondaryContainer);

    final IconData icon = _isLoadingProfile
        ? Icons.hourglass_empty
        : (isAdmin ? Icons.admin_panel_settings : Icons.work);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 6),
          Text(
            _roleLabel,
            style: theme.textTheme.labelLarge?.copyWith(color: fg),
          ),
        ],
      ),
    );
  }

  /// Widget auxiliar para mostrar características (existente).
  Widget _buildFeatureItem({
    required IconData icon,
    required String title,
    required String description,
  }) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              icon,
              color: theme.colorScheme.primary,
              size: 24,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: theme.textTheme.bodyLarge,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}