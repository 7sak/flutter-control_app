import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Ítem del carrito en memoria. La cantidad se valida contra el stock
/// del producto en cada operación.
class _CartItem {
  _CartItem({
    required this.productId,
    required this.name,
    required this.unitPrice,
    required this.stock,
    this.quantity = 1,
  });

  final String productId;
  final String name;
  final double unitPrice;
  final int stock;
  int quantity;

  double get subtotal => unitPrice * quantity;

  /// Payload mínimo que espera la RPC `process_sale`.
  Map<String, dynamic> toPayload() => <String, dynamic>{
        'product_id': productId,
        'quantity': quantity,
      };
}

/// Pantalla de Caja / POS (mini-facturación).
///
/// - Carga `products` al iniciar, con búsqueda por nombre en tiempo real.
/// - SOLO muestra productos con `stock > 0` (agotados se ocultan del POS).
/// - Carrito en memoria con validación estricta de stock.
/// - Controles `- / +` embebidos en cada tarjeta (sin modales).
/// - Barra inferior persistente con resumen y botón "Ver Carrito".
/// - Modal "Resumen de Venta" con nombre de cliente opcional.
/// - Modal "Últimas facturas" con las 20 ventas más recientes y su detalle.
/// - Cobro vía RPC `process_sale` con `p_payment_method`, `p_items` y
///   `p_customer_name`.
class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  // === Controladores de UI ===
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final TextEditingController _customerController = TextEditingController();

  // === Datos remotos ===
  List<Map<String, dynamic>> _products = <Map<String, dynamic>>[];
  bool _isLoadingProducts = true;
  String? _productsError;

  // === Carrito (en memoria, indexado por product_id) ===
  final Map<String, _CartItem> _cart = <String, _CartItem>{};

  // === Estado de venta ===
  bool _isProcessingSale = false;

  // === Filtro de búsqueda ===
  String _searchQuery = '';

  // === Método de pago ===
  static const List<String> _paymentMethods = <String>[
    'Efectivo',
    'Pago Móvil',
    'Punto de Venta',
    'Transferencia',
    'Divisa',

  ];
  String _selectedPaymentMethod = 'Efectivo';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      final String q = _searchController.text.trim();
      if (q != _searchQuery) {
        setState(() => _searchQuery = q);
      }
    });
    _loadProducts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _customerController.dispose();
    super.dispose();
  }

  // ===========================================================================
  // CARGA DE PRODUCTOS
  // ===========================================================================

  Future<void> _loadProducts() async {
    if (!mounted) return;
    setState(() {
      _isLoadingProducts = true;
      _productsError = null;
    });

    try {
      final List<Map<String, dynamic>> data =
          await Supabase.instance.client
              .from('products')
              .select('id, name, stock, selling_price')
              .order('name', ascending: true);

      if (!mounted) return;

      setState(() {
        _products = data;
        _isLoadingProducts = false;

        // Sincroniza el carrito con el stock actual.
        final Set<String> validIds = <String>{};
        final Map<String, int> stockById = <String, int>{};
        for (final Map<String, dynamic> p in _products) {
          final String id = p['id'] as String;
          validIds.add(id);
          stockById[id] = (p['stock'] as num?)?.toInt() ?? 0;
        }
        _cart.removeWhere((String id, _CartItem item) {
          if (!validIds.contains(id)) return true;
          final int s = stockById[id] ?? 0;
          if (s <= 0) return true;
          if (item.quantity > s) item.quantity = s;
          return false;
        });
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingProducts = false;
        _productsError = e.toString();
      });
      _showSnack('Error al cargar productos: $e', isError: true);
    }
  }

  // ===========================================================================
  // HELPERS DE PRODUCTO / CARRITO
  // ===========================================================================

  int _productStock(Map<String, dynamic> p) =>
      (p['stock'] as num?)?.toInt() ?? 0;

  double _productPrice(Map<String, dynamic> p) {
    final dynamic raw = p['selling_price'];
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? 0;
    return 0;
  }

  int _cartQtyFor(String productId) => _cart[productId]?.quantity ?? 0;

  double get _cartTotal {
    double total = 0;
    for (final _CartItem item in _cart.values) {
      total += item.subtotal;
    }
    return total;
  }

  int get _cartItemCount {
    int count = 0;
    for (final _CartItem item in _cart.values) {
      count += item.quantity;
    }
    return count;
  }

  /// Productos visibles en el POS:
  /// - Solo con `stock > 0` (los agotados se ocultan por completo).
  /// - Filtrados por la búsqueda activa (si la hay).
  List<Map<String, dynamic>> get _filteredProducts {
    final List<Map<String, dynamic>> sellable = _products
        .where((Map<String, dynamic> p) => _productStock(p) > 0)
        .toList();

    if (_searchQuery.isEmpty) return sellable;

    final String q = _searchQuery.toLowerCase();
    return sellable
        .where((Map<String, dynamic> p) =>
            (p['name'] as String? ?? '').toLowerCase().contains(q))
        .toList();
  }

  /// `true` si existe al menos un producto con `stock > 0` en la BD.
  bool get _hasSellableProducts =>
      _products.any((Map<String, dynamic> p) => _productStock(p) > 0);

  void _addToCart(Map<String, dynamic> product) {
    final String id = product['id'] as String;
    final String name = (product['name'] as String?) ?? 'Producto';
    final double price = _productPrice(product);
    final int stock = _productStock(product);

    if (stock <= 0) {
      _showSnack('Producto agotado', isError: true);
      return;
    }

    final _CartItem? existing = _cart[id];
    if (existing != null) {
      if (existing.quantity >= stock) {
        _showSnack(
          'No hay más stock disponible de $name',
          isError: true,
        );
        return;
      }
      setState(() => existing.quantity += 1);
    } else {
      setState(() {
        _cart[id] = _CartItem(
          productId: id,
          name: name,
          unitPrice: price,
          stock: stock,
          quantity: 1,
        );
      });
    }
  }

  void _increaseQty(String productId) {
    final _CartItem? item = _cart[productId];
    if (item == null) return;
    if (item.quantity >= item.stock) {
      _showSnack(
        'No hay más stock disponible de ${item.name}',
        isError: true,
      );
      return;
    }
    setState(() => item.quantity += 1);
  }

  void _decreaseQty(String productId) {
    final _CartItem? item = _cart[productId];
    if (item == null) return;
    setState(() {
      item.quantity -= 1;
      if (item.quantity <= 0) {
        _cart.remove(productId);
      }
    });
  }

  void _removeItem(String productId) {
    if (!_cart.containsKey(productId)) return;
    setState(() => _cart.remove(productId));
  }

  /// Vacía el carrito por completo con confirmación previa.
  Future<void> _confirmClearCart(BuildContext sheetCtx) async {
    if (_cart.isEmpty || _isProcessingSale) return;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogCtx) {
        return AlertDialog(
          title: const Text('Vaciar carrito'),
          content: const Text(
            '¿Seguro que deseas eliminar todos los productos del carrito? '
            'Se cancelará la factura actual.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogCtx).colorScheme.error,
                foregroundColor: Theme.of(dialogCtx).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Sí, vaciar'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;
    if (!mounted) return;

    setState(_cart.clear);

    if (sheetCtx.mounted && Navigator.of(sheetCtx).canPop()) {
      Navigator.of(sheetCtx).pop();
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? Colors.red.shade700 : Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ===========================================================================
  // MODAL DEL CARRITO
  // ===========================================================================

  /// Abre el bottom sheet del carrito. Llamado EXCLUSIVAMENTE desde
  /// el botón "Ver Carrito" de la barra inferior.
  Future<void> _openCartSheet() async {
    if (_cart.isEmpty || _isProcessingSale) return;
    _searchFocus.unfocus();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetCtx) {
        return StatefulBuilder(
          builder: (BuildContext _, StateSetter setSheetState) {
            return _buildCartSheet(sheetCtx, setSheetState);
          },
        );
      },
    );
  }

  Widget _buildCartSheet(
    BuildContext sheetCtx,
    StateSetter setSheetState,
  ) {
    final ThemeData theme = Theme.of(sheetCtx);

    if (_cart.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (Navigator.of(sheetCtx).canPop()) {
          Navigator.of(sheetCtx).pop();
        }
      });
      return const SizedBox.shrink();
    }

    final double total = _cartTotal;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetCtx).size.height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // === Encabezado fijo ===
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Resumen de Venta',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          '$_cartItemCount unidad(es)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _isProcessingSale
                        ? null
                        : () => _confirmClearCart(sheetCtx),
                    icon: Icon(
                      Icons.delete_sweep_outlined,
                      color: theme.colorScheme.error,
                    ),
                    label: Text(
                      'Vaciar',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: _isProcessingSale
                        ? null
                        : () => Navigator.of(sheetCtx).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // === Zona desplazable: ítems + cliente + método de pago ===
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: <Widget>[
                  // Ítems del carrito
                  ..._cart.values.map(
                    (_CartItem item) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _buildSheetItemRow(theme, item, setSheetState),
                        const Divider(height: 1),
                      ],
                    ),
                  ),

                  // Nombre del cliente (opcional)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                    child: TextField(
                      controller: _customerController,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      enabled: !_isProcessingSale,
                      decoration: const InputDecoration(
                        labelText: 'Nombre del cliente (Opcional)',
                        hintText:
                            'Si se deja vacío será Cliente 1, 2...',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),

                  // Método de pago
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Método de pago',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _paymentMethods.map((String method) {
                        final bool selected =
                            method == _selectedPaymentMethod;
                        return ChoiceChip(
                          label: Text(method),
                          selected: selected,
                          onSelected: _isProcessingSale
                              ? null
                              : (_) {
                                  setState(
                                    () => _selectedPaymentMethod = method,
                                  );
                                  setSheetState(() {});
                                },
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // === Total + botón Confirmar (fijo) ===
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Column(
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          'Total a cobrar',
                          style: theme.textTheme.titleMedium,
                        ),
                        const Spacer(),
                        Text(
                          '\$${total.toStringAsFixed(2)}',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _isProcessingSale
                            ? null
                            : () => _confirmAndProcessSale(
                                  sheetCtx,
                                  setSheetState,
                                ),
                        icon: _isProcessingSale
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.point_of_sale),
                        label: Text(
                          _isProcessingSale
                              ? 'Procesando...'
                              : 'Confirmar y Cobrar',
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSheetItemRow(
    ThemeData theme,
    _CartItem item,
    StateSetter setSheetState,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '\$${item.subtotal.toStringAsFixed(2)}',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '\$${item.unitPrice.toStringAsFixed(2)} c/u · '
                  'Stock: ${item.stock}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Disminuir',
                visualDensity: VisualDensity.compact,
                onPressed: _isProcessingSale
                    ? null
                    : () {
                        _decreaseQty(item.productId);
                        setSheetState(() {});
                      },
                icon: const Icon(Icons.remove_circle_outline),
              ),
              SizedBox(
                width: 28,
                child: Text(
                  '${item.quantity}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Aumentar',
                visualDensity: VisualDensity.compact,
                onPressed: (_isProcessingSale ||
                        item.quantity >= item.stock)
                    ? null
                    : () {
                        _increaseQty(item.productId);
                        setSheetState(() {});
                      },
                icon: const Icon(Icons.add_circle_outline),
              ),
              IconButton(
                tooltip: 'Eliminar',
                visualDensity: VisualDensity.compact,
                onPressed: _isProcessingSale
                    ? null
                    : () {
                        _removeItem(item.productId);
                        setSheetState(() {});
                      },
                icon: Icon(
                  Icons.delete_outline,
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmAndProcessSale(
    BuildContext sheetCtx,
    StateSetter setSheetState,
  ) async {
    if (_isProcessingSale || _cart.isEmpty) return;

    final double total = _cartTotal;
    final String method = _selectedPaymentMethod;
    final String customerName = _customerController.text.trim();

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogCtx) {
        return AlertDialog(
          title: const Text('Confirmar venta'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Cliente: '
                '${customerName.isEmpty ? '(por defecto)' : customerName}',
              ),
              const SizedBox(height: 4),
              Text('Método: $method'),
              const SizedBox(height: 4),
              Text(
                'Total: \$${total.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text('¿Deseas procesar el cobro?'),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Cobrar'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _isProcessingSale = true);
    setSheetState(() {});

    final List<Map<String, dynamic>> payload = _cart.values
        .map((_CartItem item) => item.toPayload())
        .toList(growable: false);

    try {
      await Supabase.instance.client.rpc(
        'process_sale',
        params: <String, dynamic>{
          'p_payment_method': method,
          'p_items': payload,
          'p_customer_name': customerName,
        },
      );

      if (!mounted) return;

      // Éxito: vaciar carrito, limpiar campo cliente, cerrar sheet.
      setState(() {
        _cart.clear();
        _isProcessingSale = false;
      });
      _customerController.clear();

      if (sheetCtx.mounted && Navigator.of(sheetCtx).canPop()) {
        Navigator.of(sheetCtx).pop();
      }

      _showSnack('Venta registrada correctamente', isError: false);

      await _loadProducts();
    } catch (e) {
      if (!mounted) return;

      setState(() => _isProcessingSale = false);

      if (sheetCtx.mounted && Navigator.of(sheetCtx).canPop()) {
        Navigator.of(sheetCtx).pop();
      }

      _showSnack('Error al procesar la venta: $e', isError: true);

      await _loadProducts();
    }
  }

  // ===========================================================================
  // MODAL DE ÚLTIMAS FACTURAS
  // ===========================================================================

  Future<void> _openInvoicesSheet() async {
    _searchFocus.unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetCtx) {
        return const _InvoicesSheet();
      },
    );
  }

  // ===========================================================================
  // BUILD
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Map<String, dynamic>> visible = _filteredProducts;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Caja / POS'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Últimas facturas',
            onPressed: _isProcessingSale ? null : _openInvoicesSheet,
            icon: const Icon(Icons.receipt_long),
          ),
          IconButton(
            tooltip: 'Recargar productos',
            onPressed: _isLoadingProducts ? null : _loadProducts,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _searchFocus.unfocus(),
              decoration: InputDecoration(
                hintText: 'Buscar producto...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Limpiar',
                        icon: const Icon(Icons.clear),
                        onPressed: () => _searchController.clear(),
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadProducts,
              child: _buildProductsList(theme, visible),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _cart.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Material(
                elevation: 8,
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: <Widget>[
                      Badge(
                        label: Text('$_cartItemCount'),
                        backgroundColor: theme.colorScheme.primary,
                        child: Icon(
                          Icons.shopping_cart,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '$_cartItemCount artículo(s)',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color:
                                    theme.colorScheme.onPrimaryContainer,
                              ),
                            ),
                            Text(
                              '\$${_cartTotal.toStringAsFixed(2)}',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color:
                                    theme.colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed:
                            _isProcessingSale ? null : _openCartSheet,
                        icon: const Icon(Icons.arrow_forward),
                        label: const Text('Ver Carrito'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildProductsList(
    ThemeData theme,
    List<Map<String, dynamic>> visible,
  ) {
    if (_isLoadingProducts) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const <Widget>[
          SizedBox(height: 120),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }

    if (_productsError != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          const SizedBox(height: 80),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: <Widget>[
                  Icon(
                    Icons.error_outline,
                    size: 56,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No se pudieron cargar los productos',
                    style: theme.textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _productsError!,
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _loadProducts,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    if (visible.isEmpty) {
      // Tres escenarios posibles para el estado vacío:
      // 1. Búsqueda activa sin coincidencias vendibles.
      // 2. No hay productos en la BD.
      // 3. Hay productos, pero TODOS tienen stock <= 0.
      final String title;
      final IconData icon;
      if (_searchQuery.isNotEmpty) {
        title = 'Sin resultados para "$_searchQuery"';
        icon = Icons.search_off;
      } else if (_products.isEmpty) {
        title = 'Aún no hay productos registrados';
        icon = Icons.inventory_2_outlined;
      } else if (!_hasSellableProducts) {
        title = 'No hay productos con stock disponible para vender';
        icon = Icons.remove_shopping_cart_outlined;
      } else {
        // Fallback (no debería alcanzarse): hay productos vendibles
        // pero el filtro no devolvió ninguno.
        title = 'No hay productos para mostrar';
        icon = Icons.inventory_2_outlined;
      }

      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          const SizedBox(height: 80),
          Icon(
            icon,
            size: 56,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              title,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Desliza hacia abajo para recargar',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: visible.length,
      itemBuilder: (BuildContext context, int index) {
        final Map<String, dynamic> product = visible[index];
        return _buildProductCard(theme, product);
      },
    );
  }

  Widget _buildProductCard(
    ThemeData theme,
    Map<String, dynamic> product,
  ) {
    final String id = product['id'] as String;
    final String name = (product['name'] as String?) ?? 'Producto';
    final int stock = _productStock(product);
    final double price = _productPrice(product);
    // Defensa: si por una condición de carrera llegara un producto
    // agotado (stock <= 0) al build, se renderiza deshabilitado.
    // El filtro `_filteredProducts` garantiza que normalmente NO ocurra.
    final bool outOfStock = stock <= 0;
    final int qtyInCart = _cartQtyFor(id);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: outOfStock ? null : () => _addToCart(product),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: outOfStock
                            ? theme.colorScheme.onSurfaceVariant
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '\$${price.toStringAsFixed(2)}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      outOfStock ? 'Sin stock' : 'Stock: $stock',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: outOfStock
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (outOfStock)
                    Chip(
                      label: const Text('Agotado'),
                      visualDensity: VisualDensity.compact,
                      backgroundColor: theme.colorScheme.errorContainer,
                      labelStyle: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    )
                  else if (qtyInCart == 0)
                    FilledButton.tonalIcon(
                      onPressed: () => _addToCart(product),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Agregar'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    )
                  else
                    _buildCompactQtyControls(id, qtyInCart, stock),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactQtyControls(String productId, int qty, int stock) {
    final ThemeData theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            tooltip: 'Disminuir',
            visualDensity: VisualDensity.compact,
            onPressed: () => _decreaseQty(productId),
            icon: const Icon(Icons.remove, size: 18),
          ),
          SizedBox(
            width: 24,
            child: Text(
              '$qty',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Aumentar',
            visualDensity: VisualDensity.compact,
            onPressed: qty >= stock ? null : () => _increaseQty(productId),
            icon: const Icon(Icons.add, size: 18),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// MODAL: ÚLTIMAS FACTURAS
// =============================================================================

/// Bottom sheet con las últimas 20 ventas y su detalle (`sale_items`).
/// Es un `StatefulWidget` propio porque carga sus propios datos al abrirse.
class _InvoicesSheet extends StatefulWidget {
  const _InvoicesSheet();

  @override
  State<_InvoicesSheet> createState() => _InvoicesSheetState();
}

class _InvoicesSheetState extends State<_InvoicesSheet> {
  List<Map<String, dynamic>> _sales = <Map<String, dynamic>>[];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadInvoices();
  }

  Future<void> _loadInvoices() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final List<dynamic> data = await Supabase.instance.client
          .from('sales')
          .select(
            'id, customer_name, total_amount, payment_method, created_at, '
            'sale_items(product_name, quantity, unit_price)',
          )
          .order('created_at', ascending: false)
          .limit(20);

      if (!mounted) return;

      setState(() {
        _sales = data
            .map((dynamic e) =>
                Map<String, dynamic>.from(e as Map<dynamic, dynamic>))
            .toList(growable: false);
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

  double _asDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Últimas facturas',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          '20 ventas más recientes',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Recargar',
                    onPressed: _isLoading ? null : _loadInvoices,
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(child: _buildContent(theme)),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(ThemeData theme) {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.error_outline,
              size: 56,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              'No se pudieron cargar las facturas',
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
              onPressed: _loadInvoices,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }

    if (_sales.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.receipt_long_outlined,
              size: 56,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'Aún no hay facturas registradas',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: _sales.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (BuildContext _, int index) {
        return _buildSaleTile(theme, _sales[index], index + 1);
      },
    );
  }

  Widget _buildSaleTile(
    ThemeData theme,
    Map<String, dynamic> sale,
    int number,
  ) {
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
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        child: Text(
          '$number',
          style: TextStyle(
            color: theme.colorScheme.onPrimaryContainer,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      title: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              customer,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '\$${total.toStringAsFixed(2)}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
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
                borderRadius: BorderRadius.circular(12),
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
        final int qty = (item['quantity'] as num?)?.toInt() ?? 0;
        final double unitPrice = _asDouble(item['unit_price']);
        final double subtotal = qty * unitPrice;

        return ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 72, right: 20),
          title: Text(
            '$qty × $itemName',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
          subtitle: Text(
            '\$${unitPrice.toStringAsFixed(2)} c/u',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: Text(
            '\$${subtotal.toStringAsFixed(2)}',
            style: theme.textTheme.titleSmall,
          ),
        );
      }).toList(),
    );
  }
}