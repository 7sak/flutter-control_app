import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Períodos disponibles para el filtro del panel financiero.
enum _Period {
  today('Hoy'),
  week('Esta Semana'),
  month('Este Mes');

  const _Period(this.label);
  final String label;
}

/// Pantalla de Finanzas (Panel financiero).
///
/// - Filtro por período (Hoy / Últimos 7 días / Mes calendario actual).
/// - Tarjetas KPI: Total Ingresado + # Ventas, Salidas, Ganancia Estimada.
/// - Desglose dinámico por método de pago.
/// - Top 5 productos más vendidos (por unidades).
/// - Libro diario unificado (ventas + egresos) ordenado desc.
/// - FAB para registrar egresos en `expenses`.
class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key});

  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen> {
  // === Período activo ===
  _Period _period = _Period.today;

  // === Estado de carga ===
  bool _isLoading = true;
  String? _error;

  // === Datos remotos del período ===
  List<Map<String, dynamic>> _sales = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _expenses = <Map<String, dynamic>>[];

  // === Categorías para egresos ===
  static const List<String> _expenseCategories = <String>[
    'Compra de mercancía',
    'Transporte / Envíos',
    'Servicios / Local',
    'Pérdida / Merma',
    'Otros',
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  // ===========================================================================
  // FECHAS Y CARGA DE DATOS
  // ===========================================================================

  /// Retorna el inicio (00:00 local) del período seleccionado.
  DateTime _periodStart() {
    final DateTime now = DateTime.now();
    switch (_period) {
      case _Period.today:
        return DateTime(now.year, now.month, now.day);
      case _Period.week:
        // Últimos 7 días incluyendo hoy.
        return DateTime(now.year, now.month, now.day)
            .subtract(const Duration(days: 6));
      case _Period.month:
        return DateTime(now.year, now.month, 1);
    }
  }

  Future<void> _loadData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final SupabaseClient client = Supabase.instance.client;
      final String startUtc = _periodStart().toUtc().toIso8601String();

      // Ventas con detalle de ítems.
      final List<Map<String, dynamic>> salesData =
          await client
              .from('sales')
              .select(
                'id, total_amount, payment_method, customer_name, sold_by, '
                'created_at, sale_items(product_name, quantity, unit_cost, unit_price)',
              )
              .gte('created_at', startUtc)
              .order('created_at', ascending: false);

      // Egresos del período.
      final List<Map<String, dynamic>> expensesData =
          await client
              .from('expenses')
              .select(
                'id, description, amount, category, created_by, created_at',
              )
              .gte('created_at', startUtc)
              .order('created_at', ascending: false);

      if (!mounted) return;

      setState(() {
        _sales = salesData;
        _expenses = expensesData;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString();
      });
    }
  }

  // ===========================================================================
  // HELPERS NUMÉRICOS / FORMATO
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
  // MÉTRICAS DERIVADAS (en memoria)
  // ===========================================================================

  double get _totalSales => _sales.fold<double>(
        0,
        (double sum, Map<String, dynamic> s) =>
            sum + _asDouble(s['total_amount']),
      );

  int get _salesCount => _sales.length;

  double get _totalExpenses => _expenses.fold<double>(
        0,
        (double sum, Map<String, dynamic> e) =>
            sum + _asDouble(e['amount']),
      );

  /// Costo de los productos vendidos (COGS): suma de unit_cost * quantity.
  double get _totalCogs {
    double total = 0;
    for (final Map<String, dynamic> sale in _sales) {
      final List<dynamic> items =
          (sale['sale_items'] as List<dynamic>?) ?? <dynamic>[];
      for (final dynamic rawItem in items) {
        final Map<String, dynamic> item =
            Map<String, dynamic>.from(rawItem as Map<dynamic, dynamic>);
        final int qty = _asInt(item['quantity']);
        final double unitCost = _asDouble(item['unit_cost']);
        total += unitCost * qty;
      }
    }
    return total;
  }

  /// Ganancia estimada = Ventas - COGS - Gastos.
  double get _estimatedProfit => _totalSales - _totalCogs - _totalExpenses;

  /// Agrupación por método de pago: método → {count, total}.
  /// Ordenada desc por monto.
  List<MapEntry<String, Map<String, dynamic>>> get _paymentMethodsSorted {
    final Map<String, Map<String, dynamic>> map =
        <String, Map<String, dynamic>>{};

    for (final Map<String, dynamic> sale in _sales) {
      final String raw = (sale['payment_method'] as String?)?.trim() ?? '';
      final String method = raw.isEmpty ? 'Otro' : raw;
      final Map<String, dynamic> entry = map.putIfAbsent(
        method,
        () => <String, dynamic>{'count': 0, 'total': 0.0},
      );
      entry['count'] = (entry['count'] as int) + 1;
      entry['total'] =
          (entry['total'] as double) + _asDouble(sale['total_amount']);
    }

    final List<MapEntry<String, Map<String, dynamic>>> entries =
        map.entries.toList();
    entries.sort(
      (MapEntry<String, Map<String, dynamic>> a,
              MapEntry<String, Map<String, dynamic>> b) =>
          (b.value['total'] as double)
              .compareTo(a.value['total'] as double),
    );
    return entries;
  }

  /// Top 5 productos por unidades vendidas.
  List<Map<String, dynamic>> get _topProducts {
    final Map<String, Map<String, dynamic>> agg =
        <String, Map<String, dynamic>>{};

    for (final Map<String, dynamic> sale in _sales) {
      final List<dynamic> items =
          (sale['sale_items'] as List<dynamic>?) ?? <dynamic>[];
      for (final dynamic rawItem in items) {
        final Map<String, dynamic> item =
            Map<String, dynamic>.from(rawItem as Map<dynamic, dynamic>);
        final String name =
            (item['product_name'] as String?)?.trim() ?? 'Producto';
        final int qty = _asInt(item['quantity']);
        final double price = _asDouble(item['unit_price']);

        final Map<String, dynamic> entry = agg.putIfAbsent(
          name,
          () => <String, dynamic>{
            'name': name,
            'qty': 0,
            'revenue': 0.0,
          },
        );
        entry['qty'] = (entry['qty'] as int) + qty;
        entry['revenue'] =
            (entry['revenue'] as double) + (qty * price);
      }
    }

    final List<Map<String, dynamic>> list = agg.values.toList();
    list.sort(
      (Map<String, dynamic> a, Map<String, dynamic> b) =>
          (b['qty'] as int).compareTo(a['qty'] as int),
    );
    return list.take(5).toList(growable: false);
  }

  /// Libro diario unificado: ventas + egresos, ordenado desc.
  List<Map<String, dynamic>> get _movements {
    final List<Map<String, dynamic>> list = <Map<String, dynamic>>[];

    for (final Map<String, dynamic> sale in _sales) {
      final String customer =
          (sale['customer_name'] as String?)?.trim() ?? '';
      list.add(<String, dynamic>{
        'type': 'sale',
        'amount': _asDouble(sale['total_amount']),
        'title': customer.isEmpty ? 'Venta' : customer,
        'subtitle':
            'Venta · ${(sale['payment_method'] as String?) ?? '-'}',
        'created_at': sale['created_at'],
      });
    }

    for (final Map<String, dynamic> expense in _expenses) {
      list.add(<String, dynamic>{
        'type': 'expense',
        'amount': _asDouble(expense['amount']),
        'title':
            (expense['description'] as String?)?.trim() ?? 'Sin descripción',
        'subtitle':
            'Egreso · ${(expense['category'] as String?) ?? '-'}',
        'created_at': expense['created_at'],
      });
    }

    list.sort((Map<String, dynamic> a, Map<String, dynamic> b) {
      final DateTime dtA =
          DateTime.tryParse(a['created_at']?.toString() ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime dtB =
          DateTime.tryParse(b['created_at']?.toString() ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0);
      return dtB.compareTo(dtA);
    });

    return list;
  }

  // ===========================================================================
  // FORMULARIO: REGISTRAR SALIDA
  // ===========================================================================

  Future<void> _openExpenseSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetCtx) {
        return const _ExpenseFormSheet(
          categories: _expenseCategories,
        );
      },
    );

    // Recargar después de cerrar el sheet (por si se insertó un egreso).
    if (mounted) {
      await _loadData();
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
        title: const Text('Finanzas'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Recargar',
            onPressed: _isLoading ? null : _loadData,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // === Selector de período ===
              _buildPeriodSelector(),
              const SizedBox(height: 12),

              // === Contenido principal ===
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 64),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                _buildErrorState(theme)
              else ...<Widget>[
                _buildKpiSection(theme),
                const SizedBox(height: 16),
                _buildPaymentMethodsSection(theme),
                const SizedBox(height: 16),
                _buildTopProductsSection(theme),
                const SizedBox(height: 16),
                _buildMovementsSection(theme),
              ],
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isLoading ? null : _openExpenseSheet,
        icon: const Icon(Icons.remove_circle_outline),
        label: const Text('Registrar Salida'),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SECCIÓN: SELECTOR DE PERÍODO
  // ---------------------------------------------------------------------------

  Widget _buildPeriodSelector() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: _Period.values.map((_Period p) {
        final bool selected = _period == p;
        return ChoiceChip(
          label: Text(p.label),
          selected: selected,
          onSelected: (_) {
            if (_period == p) return;
            setState(() => _period = p);
            _loadData();
          },
        );
      }).toList(),
    );
  }

  // ---------------------------------------------------------------------------
  // SECCIÓN: ERROR
  // ---------------------------------------------------------------------------

  Widget _buildErrorState(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.error_outline,
            size: 56,
            color: theme.colorScheme.error,
          ),
          const SizedBox(height: 12),
          Text(
            'No se pudieron cargar los datos',
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            _error!,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _loadData,
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SECCIÓN: KPIs
  // ---------------------------------------------------------------------------

  Widget _buildKpiSection(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Tarjeta principal: Total Ingresado + # ventas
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
                      Icons.trending_up,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Total Ingresado',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  _money(_totalSales),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$_salesCount venta(s) en el período',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Dos tarjetas compactas: Salidas + Ganancia
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: _buildCompactKpi(
                theme,
                title: 'Salidas',
                value: _money(_totalExpenses),
                icon: Icons.trending_down,
                color: Colors.red.shade700,
                subtitle: '${_expenses.length} egreso(s)',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildCompactKpi(
                theme,
                title: 'Ganancia Est.',
                value: _money(_estimatedProfit),
                icon: Icons.savings_outlined,
                color: theme.colorScheme.primary,
                subtitle:
                    'Ventas − costo − gastos',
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
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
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
              style: theme.textTheme.titleLarge?.copyWith(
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
  // SECCIÓN: MÉTODOS DE PAGO
  // ---------------------------------------------------------------------------

  Widget _buildPaymentMethodsSection(ThemeData theme) {
    final List<MapEntry<String, Map<String, dynamic>>> methods =
        _paymentMethodsSorted;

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
                  Icons.account_balance_wallet_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Ingresos por Método de Pago',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (methods.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No hay ventas en este período.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ...methods.map(
                (MapEntry<String, Map<String, dynamic>> e) =>
                    _buildPaymentMethodRow(theme, e.key, e.value),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentMethodRow(
    ThemeData theme,
    String method,
    Map<String, dynamic> data,
  ) {
    final int count = data['count'] as int;
    final double total = data['total'] as double;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              method,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$count transacción(es)',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            _money(total),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SECCIÓN: TOP PRODUCTOS
  // ---------------------------------------------------------------------------

  Widget _buildTopProductsSection(ThemeData theme) {
    final List<Map<String, dynamic>> top = _topProducts;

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
                  Icons.local_fire_department_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Top Productos Más Vendidos',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (top.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Aún no hay productos vendidos en este período.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ...List<Widget>.generate(top.length, (int index) {
                final Map<String, dynamic> product = top[index];
                return _buildTopProductRow(theme, index + 1, product);
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildTopProductRow(
    ThemeData theme,
    int position,
    Map<String, dynamic> product,
  ) {
    final String name = (product['name'] as String?) ?? 'Producto';
    final int qty = (product['qty'] as int?) ?? 0;
    final double revenue = (product['revenue'] as double?) ?? 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 16,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Text(
              '#$position',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '$qty unidad(es) vendida(s)',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Text(
            _money(revenue),
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SECCIÓN: LIBRO DIARIO
  // ---------------------------------------------------------------------------

  Widget _buildMovementsSection(ThemeData theme) {
    final List<Map<String, dynamic>> movements = _movements;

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
                  Icons.receipt_long_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Libro Diario de Movimientos',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (movements.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No hay movimientos registrados en este período.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ...movements.map(
                (Map<String, dynamic> m) => _buildMovementRow(theme, m),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMovementRow(
    ThemeData theme,
    Map<String, dynamic> movement,
  ) {
    final bool isSale = movement['type'] == 'sale';
    final double amount = (movement['amount'] as double?) ?? 0;
    final String title = (movement['title'] as String?) ?? '';
    final String subtitle = (movement['subtitle'] as String?) ?? '';
    final String dateStr = _formatDateTime(movement['created_at']);
    final Color color =
        isSale ? const Color(0xFF1B8A5A) : Colors.red.shade700;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isSale ? Icons.arrow_downward : Icons.arrow_upward,
              color: color,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '$subtitle · $dateStr',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${isSale ? '+' : '-'}${_money(amount)}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// BOTTOM SHEET: REGISTRAR EGRESO
// =============================================================================

/// Formulario para insertar un nuevo egreso en `expenses`.
/// Devuelve `true` por `Navigator.pop` cuando se inserta con éxito.
class _ExpenseFormSheet extends StatefulWidget {
  const _ExpenseFormSheet({required this.categories});

  final List<String> categories;

  @override
  State<_ExpenseFormSheet> createState() => _ExpenseFormSheetState();
}

class _ExpenseFormSheetState extends State<_ExpenseFormSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();

  String? _selectedCategory;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.categories.first;
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedCategory == null) return;

    final User? user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      _showError('Sesión expirada. Vuelve a iniciar sesión.');
      return;
    }

    setState(() => _isSaving = true);

    try {
      final double amount = double.parse(
        _amountController.text.replaceAll(',', '.').trim(),
      );

      await Supabase.instance.client.from('expenses').insert(
        <String, dynamic>{
          'description': _descriptionController.text.trim(),
          'amount': amount,
          'category': _selectedCategory,
          'created_by': user.id,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        },
      );

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showError('Error al guardar el egreso: $e');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Registrar Salida',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          'Añade un nuevo egreso',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Form
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      TextFormField(
                        controller: _descriptionController,
                        enabled: !_isSaving,
                        textCapitalization: TextCapitalization.sentences,
                        maxLength: 120,
                        decoration: const InputDecoration(
                          labelText: 'Descripción',
                          hintText: 'Ej. Compra de 20 cajas',
                          prefixIcon: Icon(Icons.description_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: (String? value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'La descripción es requerida';
                          }
                          if (value.trim().length < 3) {
                            return 'Mínimo 3 caracteres';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _amountController,
                        enabled: !_isSaving,
                        keyboardType:
                            const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Monto (\$)',
                          hintText: '0.00',
                          prefixIcon: Icon(Icons.attach_money),
                          border: OutlineInputBorder(),
                        ),
                        validator: (String? value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'El monto es requerido';
                          }
                          final double? parsed = double.tryParse(
                            value.replaceAll(',', '.').trim(),
                          );
                          if (parsed == null) {
                            return 'Ingresa un monto válido';
                          }
                          if (parsed <= 0) {
                            return 'El monto debe ser mayor a 0';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Categoría',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: widget.categories.map((String cat) {
                          final bool selected = cat == _selectedCategory;
                          return ChoiceChip(
                            label: Text(cat),
                            selected: selected,
                            onSelected: _isSaving
                                ? null
                                : (_) => setState(
                                      () => _selectedCategory = cat,
                                    ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Botón submit fijo
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isSaving ? null : _submit,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(
                      _isSaving ? 'Guardando...' : 'Guardar egreso',
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}