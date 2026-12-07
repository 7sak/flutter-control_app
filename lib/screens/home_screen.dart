import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'login_screen.dart';

/// Primera pestaña — Dashboard de inicio.
///
/// - Conserva la tarjeta de Sesión Activa y el flujo de cierre de sesión.
/// - Muestra 3 KPIs del día: ventas ($), facturas emitidas, stock bajo.
/// - Accesos directos a Caja / POS e Inventario (via callback al padre).
/// - Actividad reciente: las últimas 4 ventas con su detalle.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.onNavigateToTab});

  /// Callback opcional para cambiar de pestaña desde el dashboard.
  /// 0 = Inicio, 1 = Inventario, 2 = Caja / POS, 3 = Finanzas (si admin).
  final void Function(int tabIndex)? onNavigateToTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // === Sesión / perfil ===
  String _email = '';
  String? _role; // 'admin' | 'worker' | null
  bool _isLoadingProfile = true;
  bool _isSigningOut = false;

  // === Dashboard ===
  bool _isLoadingDashboard = true;
  String? _dashboardError;
  double _todaySalesTotal = 0;
  int _todaySalesCount = 0;
  int _lowStockCount = 0;
  List<Map<String, dynamic>> _recentSales = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _loadDashboard();
  }

  // ===========================================================================
  // HELPERS DE FORMATO
  // ===========================================================================

  double _asDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

  int _asInt(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }

  String _money(double value) => '\$${value.toStringAsFixed(2)}';

  String _formatDateTime(dynamic raw) {
    if (raw == null) return '';
    DateTime? dt;
    if (raw is DateTime) {
      dt = raw;
    } else if (raw is String) {
      dt = DateTime.tryParse(raw);
    }
    if (dt == null) return raw.toString();
    final DateTime local = dt.toLocal();
    final String dd = local.day.toString().padLeft(2, '0');
    final String mm = local.month.toString().padLeft(2, '0');
    final String yyyy = local.year.toString();
    final String hh = local.hour.toString().padLeft(2, '0');
    final String min = local.minute.toString().padLeft(2, '0');
    return '$dd/$mm/$yyyy $hh:$min';
  }

  // ===========================================================================
  // CARGA: PERFIL (INTACTO)
  // ===========================================================================

  Future<void> _loadProfile() async {
    final User? user = Supabase.instance.client.auth.currentUser;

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

  // ===========================================================================
  // CARGA: DASHBOARD (KPIs + ACTIVIDAD)
  // ===========================================================================

  Future<void> _loadDashboard() async {
    if (!mounted) return;
    setState(() {
      _isLoadingDashboard = true;
      _dashboardError = null;
    });

    try {
      final DateTime now = DateTime.now();
      final DateTime startLocal = DateTime(now.year, now.month, now.day);
      final String startUtc = startLocal.toUtc().toIso8601String();

      // Ventas del día (solo total_amount para sumar y contar).
      final List<dynamic> salesToday = await Supabase.instance.client
          .from('sales')
          .select('total_amount')
          .gte('created_at', startUtc);

      // Productos con stock bajo (<= 5, incluye 0 = agotado).
      final List<dynamic> lowStock = await Supabase.instance.client
          .from('products')
          .select('id')
          .lte('stock', 5);

      // Últimas 4 ventas con detalle.
      final List<dynamic> recent = await Supabase.instance.client
          .from('sales')
          .select(
            'id, customer_name, total_amount, payment_method, created_at, '
            'sale_items(product_name, quantity, unit_price)',
          )
          .order('created_at', ascending: false)
          .limit(4);

      if (!mounted) return;

      double total = 0;
      for (final dynamic s in salesToday) {
        final Map<String, dynamic> map =
            Map<String, dynamic>.from(s as Map<dynamic, dynamic>);
        total += _asDouble(map['total_amount']);
      }

      setState(() {
        _todaySalesTotal = total;
        _todaySalesCount = salesToday.length;
        _lowStockCount = lowStock.length;
        _recentSales = recent
            .map((dynamic e) =>
                Map<String, dynamic>.from(e as Map<dynamic, dynamic>))
            .toList(growable: false);
        _isLoadingDashboard = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingDashboard = false;
        _dashboardError = e.toString();
      });
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait(<Future<void>>[
      _loadProfile(),
      _loadDashboard(),
    ]);
  }

  // ===========================================================================
  // SESIÓN / LOGOUT (INTACTO)
  // ===========================================================================

  String get _roleLabel {
    if (_isLoadingProfile) return 'Cargando...';
    if (_role == 'admin') return 'Administrador';
    if (_role == 'worker') return 'Operador';
    return 'Sin rol';
  }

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

  Future<void> _signOut() async {
    if (_isSigningOut) return;
    setState(() => _isSigningOut = true);

    try {
      await Supabase.instance.client.auth.signOut();

      if (!mounted) return;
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

  // ===========================================================================
  // BUILD
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inicio'),
        elevation: 1,
        actions: <Widget>[
          IconButton(
            tooltip: 'Recargar',
            onPressed: _isLoadingDashboard ? null : _refreshAll,
            icon: const Icon(Icons.refresh),
          ),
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
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildSessionCard(theme),
              const SizedBox(height: 16),
              _buildKpiSection(theme),
              const SizedBox(height: 16),
              _buildQuickActions(theme),
              const SizedBox(height: 16),
              _buildRecentActivity(theme),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tarjeta de sesión (INTACTA)
  // ---------------------------------------------------------------------------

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

  // ---------------------------------------------------------------------------
  // KPIs
  // ---------------------------------------------------------------------------

  Widget _buildKpiSection(ThemeData theme) {
    if (_isLoadingDashboard) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_dashboardError != null) {
      return Card(
        elevation: 1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: <Widget>[
              Icon(
                Icons.error_outline,
                size: 40,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 8),
              Text(
                'No se pudieron cargar los KPIs',
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                _dashboardError!,
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _loadDashboard,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    final bool hasLowStock = _lowStockCount > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // KPI 1 — Ventas del día (destacado, verde)
        Card(
          elevation: 2,
          color: const Color(0xFF1B8A5A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.attach_money,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Ventas del día',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  _money(_todaySalesTotal),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // KPIs 2 y 3 lado a lado
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: _buildCompactKpi(
                theme,
                title: 'Facturas hoy',
                value: '$_todaySalesCount',
                icon: Icons.receipt_long,
                color: theme.colorScheme.primary,
                subtitle: _todaySalesCount == 1
                    ? '1 venta'
                    : '$_todaySalesCount ventas',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildCompactKpi(
                theme,
                title: 'Stock bajo',
                value: '$_lowStockCount',
                icon: hasLowStock
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_outline,
                color:
                    hasLowStock ? const Color(0xFFF59E0B) : Colors.green,
                subtitle: hasLowStock
                    ? 'Revisar inventario'
                    : 'Todo en orden',
                alert: hasLowStock,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCompactKpi(
    ThemeData theme, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    required String subtitle,
    bool alert = false,
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: alert
            ? BorderSide(
                color: color.withValues(alpha: 0.5),
                width: 1.5,
              )
            : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Accesos directos
  // ---------------------------------------------------------------------------

  Widget _buildQuickActions(ThemeData theme) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: _buildQuickActionCard(
            theme,
            title: 'Nueva Venta',
            icon: Icons.point_of_sale,
            color: theme.colorScheme.primary,
            onTap: () => widget.onNavigateToTab?.call(2),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildQuickActionCard(
            theme,
            title: 'Inventario',
            icon: Icons.inventory_2_outlined,
            color: theme.colorScheme.secondary,
            onTap: () => widget.onNavigateToTab?.call(1),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickActionCard(
    ThemeData theme, {
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: 18,
            horizontal: 12,
          ),
          child: Column(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 28),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Actividad reciente
  // ---------------------------------------------------------------------------

  Widget _buildRecentActivity(ThemeData theme) {
    return Card(
      elevation: 1,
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
                Icon(
                  Icons.history,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Actividad Reciente',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_isLoadingDashboard)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_recentSales.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Aún no hay ventas registradas.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ..._recentSales.map(
                (Map<String, dynamic> sale) => _buildSaleTile(theme, sale),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSaleTile(ThemeData theme, Map<String, dynamic> sale) {
    final String? rawCustomer = sale['customer_name'] as String?;
    final String customer =
        (rawCustomer == null || rawCustomer.trim().isEmpty)
            ? 'Cliente'
            : rawCustomer.trim();
    final double total = _asDouble(sale['total_amount']);
    final String method =
        (sale['payment_method'] as String?)?.trim() ?? '-';
    final String dateStr = _formatDateTime(sale['created_at']);
    final List<dynamic> items =
        (sale['sale_items'] as List<dynamic>?) ?? <dynamic>[];

    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(
        left: 8,
        right: 8,
        bottom: 8,
      ),
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        child: Icon(
          Icons.receipt_long,
          color: theme.colorScheme.onPrimaryContainer,
          size: 20,
        ),
      ),
      title: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              customer,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _money(total),
            style: theme.textTheme.titleSmall?.copyWith(
              color: const Color(0xFF1B8A5A),
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                method,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              dateStr,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      children: items.map((dynamic rawItem) {
        final Map<String, dynamic> item =
            Map<String, dynamic>.from(rawItem as Map<dynamic, dynamic>);
        final String itemName =
            (item['product_name'] as String?) ?? 'Producto';
        final int qty = _asInt(item['quantity']);
        final double unitPrice = _asDouble(item['unit_price']);
        final double subtotal = qty * unitPrice;

        return ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          title: Text(
            '$qty × $itemName',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
          subtitle: Text(
            '${_money(unitPrice)} c/u',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: Text(
            _money(subtotal),
            style: theme.textTheme.titleSmall,
          ),
        );
      }).toList(),
    );
  }
}