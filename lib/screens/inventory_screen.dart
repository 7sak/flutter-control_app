import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Modos de ordenamiento disponibles para la lista de productos.
enum _SortMode {
  nameAsc('Alfabético (A - Z)'),
  stockDesc('Mayor stock primero'),
  stockAsc('Menor stock / Por agotarse');

  const _SortMode(this.label);
  final String label;
}

/// Pantalla de gestión de inventario.
/// Se conecta a Supabase para listar, crear y actualizar productos.
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  // Instancia de Supabase para las consultas
  late final SupabaseClient _supabase;

  // Estado de carga
  bool _isLoading = true;
  bool _isSaving = false;

  // Rol del usuario autenticado; por defecto se aplican permisos de worker.
  String _userRole = 'worker';

  // Lista de productos
  List<Map<String, dynamic>> _products = [];

  // Controladores para el formulario
  late TextEditingController _nameController;
  late TextEditingController _stockController;
  late TextEditingController _costPriceController;
  late TextEditingController _sellingPriceController;

  // Key para validar el formulario
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  // Modo de ordenamiento activo (por defecto: alfabético A-Z)
  _SortMode _sortMode = _SortMode.nameAsc;

  @override
  void initState() {
    super.initState();
    // Inicializar Supabase
    _supabase = Supabase.instance.client;

    // Inicializar controladores
    _nameController = TextEditingController();
    _stockController = TextEditingController();
    _costPriceController = TextEditingController();
    _sellingPriceController = TextEditingController();

    // Cargar productos al iniciar la pantalla
    _loadProducts();
  }

  @override
  void dispose() {
    // Limpiar controladores
    _nameController.dispose();
    _stockController.dispose();
    _costPriceController.dispose();
    _sellingPriceController.dispose();
    super.dispose();
  }

  /// Aplica el orden actual a `_products` en memoria.
  /// No realiza consultas a Supabase.
  void _applySort() {
    _products.sort((Map<String, dynamic> a, Map<String, dynamic> b) {
      switch (_sortMode) {
        case _SortMode.nameAsc:
          final String nameA = (a['name'] as String? ?? '').toLowerCase();
          final String nameB = (b['name'] as String? ?? '').toLowerCase();
          return nameA.compareTo(nameB);
        case _SortMode.stockDesc:
          final int stockA = (a['stock'] as num?)?.toInt() ?? 0;
          final int stockB = (b['stock'] as num?)?.toInt() ?? 0;
          return stockB.compareTo(stockA);
        case _SortMode.stockAsc:
          final int stockA = (a['stock'] as num?)?.toInt() ?? 0;
          final int stockB = (b['stock'] as num?)?.toInt() ?? 0;
          return stockA.compareTo(stockB);
      }
    });
  }

  /// Cargar productos y consultar el rol del usuario autenticado.
  Future<void> _loadProducts() async {
    if (mounted) {
      setState(() => _isLoading = true);
    }

    List<Map<String, dynamic>> loadedProducts = [];
    String loadedRole = 'worker';

    try {
      final response = await _supabase
          .from('products')
          .select('*')
          .order('created_at', ascending: false);
      loadedProducts = List<Map<String, dynamic>>.from(response);
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showErrorSnackBar('Error al cargar productos: $e');
      }
      return;
    }

    // Consultar el rol antes de habilitar las acciones de la pantalla para
    // evitar que un administrador abra el modal mientras aún figura worker.
    final userId = _supabase.auth.currentUser?.id;
    if (userId != null) {
      try {
        final profile = await _supabase
            .from('profiles')
            .select('role')
            .eq('id', userId)
            .maybeSingle();
        loadedRole = profile?['role'] as String? ?? 'worker';
      } catch (_) {
        loadedRole = 'worker';
      }
    }

    if (!mounted) return;
    setState(() {
      _products = loadedProducts;
      _userRole = loadedRole;
      _applySort();
      _isLoading = false;
    });
  }

  /// Insertar nuevo producto en Supabase.
  /// Valida el formulario antes de guardar.
  Future<void> _insertProduct() async {
    // Validar formulario
    if (!_formKey.currentState!.validate()) {
      return;
    }

    try {
      setState(() {
        _isSaving = true;
      });

      // Preparar datos del producto
      final newProduct = {
        'name': _nameController.text.trim(),
        'stock': int.parse(_stockController.text),
        'cost_price': double.parse(_costPriceController.text),
        'selling_price': double.parse(_sellingPriceController.text),
        'created_at': DateTime.now().toIso8601String(),
      };

      // Insertar en Supabase
      await _supabase.from('products').insert(newProduct);

      if (mounted) {
        // Cerrar diálogo
        Navigator.of(context).pop();

        // Mostrar mensaje de éxito
        _showSuccessSnackBar('Producto agregado correctamente');

        // Recargar lista de productos
        await _loadProducts();
      }

      // Limpiar formulario
      _clearForm();
    } catch (e) {
      if (mounted) {
        _showErrorSnackBar('Error al guardar producto: $e');
      }
    } finally {
      setState(() {
        _isSaving = false;
      });
    }
  }

  /// Limpiar todos los campos del formulario
  void _clearForm() {
    _nameController.clear();
    _stockController.clear();
    _costPriceController.clear();
    _sellingPriceController.clear();
  }

  /// Mostrar diálogo para agregar nuevo producto
  void _showAddProductDialog() {
    // Limpiar formulario antes de mostrar
    _clearForm();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) {
            return AlertDialog(
              title: const Text('Agregar Nuevo Producto'),
              contentPadding: const EdgeInsets.all(20),
              content: SingleChildScrollView(
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Campo: Nombre del producto
                      TextFormField(
                        controller: _nameController,
                        decoration: InputDecoration(
                          labelText: 'Nombre del Producto',
                          prefixIcon: const Icon(Icons.shopping_bag),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          filled: true,
                          fillColor: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.05),
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'El nombre es requerido';
                          }
                          if (value.length < 3) {
                            return 'El nombre debe tener al menos 3 caracteres';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),

                      // Campo: Stock
                      TextFormField(
                        controller: _stockController,
                        decoration: InputDecoration(
                          labelText: 'Stock (cantidad)',
                          prefixIcon: const Icon(Icons.inventory_2),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          filled: true,
                          fillColor: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.05),
                        ),
                        keyboardType: TextInputType.number,
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'El stock es requerido';
                          }
                          if (int.tryParse(value) == null) {
                            return 'Ingresa un número válido';
                          }
                          if (int.parse(value) < 0) {
                            return 'El stock no puede ser negativo';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),

                      // Campo: Precio de costo
                      TextFormField(
                        controller: _costPriceController,
                        decoration: InputDecoration(
                          labelText: 'Precio de Costo (\$)',
                          prefixIcon: const Icon(Icons.attach_money),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          filled: true,
                          fillColor: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.05),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'El precio de costo es requerido';
                          }
                          if (double.tryParse(value) == null) {
                            return 'Ingresa un precio válido';
                          }
                          if (double.parse(value) < 0) {
                            return 'El precio no puede ser negativo';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),

                      // Campo: Precio de venta
                      TextFormField(
                        controller: _sellingPriceController,
                        decoration: InputDecoration(
                          labelText: 'Precio de Venta (\$)',
                          prefixIcon: const Icon(Icons.sell),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          filled: true,
                          fillColor: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.05),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'El precio de venta es requerido';
                          }
                          if (double.tryParse(value) == null) {
                            return 'Ingresa un precio válido';
                          }
                          final sellingPrice = double.parse(value);
                          final costPrice =
                              double.tryParse(_costPriceController.text) ?? 0;

                          if (sellingPrice < costPrice) {
                            return 'El precio de venta debe ser mayor al costo';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                // Botón: Cancelar
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                  child: const Text('Cancelar'),
                ),
                // Botón: Guardar
                FilledButton(
                  onPressed: _isSaving ? null : _insertProduct,
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Text('Guardar'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Abre el formulario de reabastecimiento independiente.
  Future<void> _showRestockDialog({
    Map<String, dynamic>? initialProduct,
  }) async {
    if (_products.isEmpty) {
      _showErrorSnackBar('No hay productos disponibles para reabastecer');
      return;
    }

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _RestockDialog(
        supabase: _supabase,
        products: List<Map<String, dynamic>>.unmodifiable(_products),
        userRole: _userRole,
        initialProduct: initialProduct,
      ),
    );

    if (!mounted || result != true) return;
    await _loadProducts();
    if (mounted) {
      _showSuccessSnackBar('Reabastecimiento realizado correctamente');
    }
  }

  /// Mostrar mensaje de éxito (SnackBar)
  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.secondary,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Mostrar mensaje de error (SnackBar)
  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventario'),
        elevation: 1,
        actions: [
          // Selector de ordenamiento
          PopupMenuButton<_SortMode>(
            tooltip: 'Ordenar productos',
            icon: const Icon(Icons.sort),
            initialValue: _sortMode,
            onSelected: (_SortMode mode) {
              setState(() {
                _sortMode = mode;
                _applySort();
              });
            },
            itemBuilder: (BuildContext context) {
              return _SortMode.values.map((_SortMode mode) {
                final bool isSelected = mode == _sortMode;
                return PopupMenuItem<_SortMode>(
                  value: mode,
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 20,
                        child: isSelected
                            ? Icon(
                                Icons.check,
                                size: 18,
                                color: Theme.of(context).colorScheme.primary,
                              )
                            : null,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(mode.label)),
                    ],
                  ),
                );
              }).toList();
            },
          ),
          // Botón de actualización en la AppBar
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _loadProducts,
            tooltip: 'Actualizar',
          ),
        ],
      ),
      body: _buildBody(),
      // Acciones principales: crear un producto o reabastecer uno existente.
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'inventory_restock',
            onPressed:
                _products.isEmpty ? null : () => _showRestockDialog(),
            icon: const Icon(Icons.add_box_outlined),
            label: const Text('Reabastecer'),
          ),
          const SizedBox(height: 12),
          FloatingActionButton.extended(
            heroTag: 'inventory_add_product',
            onPressed: _showAddProductDialog,
            icon: const Icon(Icons.add),
            label: const Text('Nuevo producto'),
          ),
        ],
      ),
    );
  }

  /// Subtítulo discreto que indica el orden activo sobre la lista.
  Widget _buildSortIndicator() {
    final ThemeData theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: theme.colorScheme.surfaceContainerHighest,
      child: Row(
        children: <Widget>[
          Icon(
            Icons.sort,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Ordenado por: ${_sortMode.label}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Construir el cuerpo de la pantalla.
  /// Muestra indicador de carga, lista vacía o lista de productos.
  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (_products.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.inbox,
              size: 64,
              color: Theme.of(context)
                  .colorScheme
                  .primary
                  .withValues(alpha: 0.03),
            ),
            const SizedBox(height: 16),
            Text(
              'No hay productos',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Toca el botón + para agregar tu primer producto',
              style: Theme.of(context).textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Column(
      children: <Widget>[
        _buildSortIndicator(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadProducts,
            child: ListView.builder(
              key: ValueKey<_SortMode>(_sortMode),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
              itemCount: _products.length,
              itemBuilder: (context, index) {
                final product = _products[index];
                return _buildProductCard(product);
              },
            ),
          ),
        ),
      ],
    );
  }

  /// Construir tarjeta de producto.
  /// Muestra: nombre, stock, precio de costo y precio de venta.
  Widget _buildProductCard(Map<String, dynamic> product) {
    final name = product['name'] ?? 'Sin nombre';
    final int stock = (product['stock'] as num?)?.toInt() ?? 0;
    final costPrice = product['cost_price'] ?? 0.0;
    final sellingPrice = product['selling_price'] ?? 0.0;

    // Calcular ganancia por producto
    final profit = sellingPrice - costPrice;
    final profitPercentage =
        costPrice > 0 ? ((profit / costPrice) * 100) : 0.0;

    // Color y etiqueta del badge de stock
    final Color stockColor = _getStockColor(stock);
    final String stockLabel = stock <= 0
        ? 'Agotado (0)'
        : 'Stock: $stock unidades';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Fila superior: Nombre y Stock
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Theme.of(context).textTheme.titleLarge,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      // Badge de stock con color según criticidad
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: stockColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          stockLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: stockColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Icono de producto
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.01),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.shopping_bag,
                    color: Theme.of(context).colorScheme.primary,
                    size: 28,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Fila de precios: Costo, Venta, Ganancia
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Precio de costo
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Precio Costo',
                      style:
                          Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: Colors.grey,
                                fontSize: 11,
                              ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '\$${costPrice.toStringAsFixed(2)}',
                      style:
                          Theme.of(context).textTheme.titleLarge?.copyWith(
                                color: Theme.of(context).colorScheme.error,
                                fontWeight: FontWeight.w700,
                              ),
                    ),
                  ],
                ),
                // Separador visual
                Container(
                  width: 1,
                  height: 40,
                  color: Colors.grey.withValues(alpha: 0.02),
                ),
                // Precio de venta
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Precio Venta',
                      style:
                          Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: Colors.grey,
                                fontSize: 11,
                              ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '\$${sellingPrice.toStringAsFixed(2)}',
                      style:
                          Theme.of(context).textTheme.titleLarge?.copyWith(
                                color: Theme.of(context).colorScheme.secondary,
                                fontWeight: FontWeight.w700,
                              ),
                    ),
                  ],
                ),
                // Ganancia y porcentaje
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Ganancia',
                      style:
                          Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: Colors.grey,
                                fontSize: 11,
                              ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          '\$${profit.toStringAsFixed(2)}',
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.secondary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .secondary
                                .withValues(alpha: 0.02),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '${profitPercentage.toStringAsFixed(1)}%',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.secondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () => _showRestockDialog(initialProduct: product),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('+ Stock'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Color según criticidad del stock:
  /// - `stock <= 0` → rojo (Agotado)
  /// - `1..5`       → ámbar (Stock bajo)
  /// - `> 5`        → verde/neutral (Stock saludable)
  Color _getStockColor(int stock) {
    if (stock <= 0) {
      return Colors.red;
    } else if (stock <= 5) {
      return const Color(0xFFF59E0B);
    } else {
      return Theme.of(context).colorScheme.secondary;
    }
  }
}

/// Formulario aislado de reabastecimiento.
/// Sus controladores y FocusNodes viven exactamente lo mismo que este State.
class _RestockDialog extends StatefulWidget {
  const _RestockDialog({
    required this.supabase,
    required this.products,
    required this.userRole,
    this.initialProduct,
  });

  final SupabaseClient supabase;
  final List<Map<String, dynamic>> products;
  final String userRole;
  final Map<String, dynamic>? initialProduct;

  @override
  State<_RestockDialog> createState() => _RestockDialogState();
}

class _RestockDialogState extends State<_RestockDialog> {
  late final TextEditingController _searchController;
  late final TextEditingController _quantityController;
  late final TextEditingController _costController;
  late final TextEditingController _sellingController;

  late final FocusNode _searchFocusNode;
  late final FocusNode _quantityFocusNode;
  late final FocusNode _costFocusNode;
  late final FocusNode _sellingFocusNode;

  Map<String, dynamic>? _selectedProduct;
  String _searchQuery = '';
  bool _registerExpense = false;
  bool _isRestocking = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _quantityController = TextEditingController();
    _costController = TextEditingController();
    _sellingController = TextEditingController();

    _searchFocusNode = FocusNode(debugLabel: 'restock-search');
    _quantityFocusNode = FocusNode(debugLabel: 'restock-quantity');
    _costFocusNode = FocusNode(debugLabel: 'restock-cost');
    _sellingFocusNode = FocusNode(debugLabel: 'restock-selling');

    _selectedProduct = widget.initialProduct;
    if (_selectedProduct != null) {
      _fillPrices(_selectedProduct!);
      _searchController.text =
          _selectedProduct!['name'] as String? ?? '';
      _searchQuery = _searchController.text;
    }
  }

  @override
  void dispose() {
    // Quitar el foco antes de liberar sus nodos al desmontarse la ruta.
    FocusManager.instance.primaryFocus?.unfocus();
    _searchController.dispose();
    _quantityController.dispose();
    _costController.dispose();
    _sellingController.dispose();
    _searchFocusNode.dispose();
    _quantityFocusNode.dispose();
    _costFocusNode.dispose();
    _sellingFocusNode.dispose();
    super.dispose();
  }

  void _unfocusFields() {
    _searchFocusNode.unfocus();
    _quantityFocusNode.unfocus();
    _costFocusNode.unfocus();
    _sellingFocusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _fillPrices(Map<String, dynamic> product) {
    final cost = (product['cost_price'] as num?)?.toDouble() ?? 0;
    final selling = (product['selling_price'] as num?)?.toDouble() ?? 0;
    _costController.text = cost.toStringAsFixed(2);
    _sellingController.text = selling.toStringAsFixed(2);
  }

  double _parsePrice(String value) =>
      double.tryParse(value.trim().replaceAll(',', '.')) ?? double.nan;

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _priceSummary(
    String label,
    TextEditingController controller,
    dynamic oldValue,
  ) {
    final oldPrice = (oldValue as num?)?.toDouble() ?? 0;
    final parsed = _parsePrice(controller.text);
    final newPrice = parsed.isNaN ? oldPrice : parsed;
    if ((newPrice - oldPrice).abs() < 0.000001) {
      return '$label: sin cambios';
    }
    return '$label: \$${oldPrice.toStringAsFixed(2)} → '
        '\$${newPrice.toStringAsFixed(2)}';
  }

  Future<void> _continueRestock({
    required int currentStock, required int quantity,
  }) async {
    final product = _selectedProduct;
    if (product == null) {
      _showError('Selecciona un producto');
      return;
    }

    final amount = int.tryParse(_quantityController.text.trim());
    if (amount == null || amount <= 0) {
      _showError('La cantidad debe ser un entero mayor que 0');
      return;
    }

    final newCost = _parsePrice(_costController.text);
    final newSelling = _parsePrice(_sellingController.text);
    if (newCost.isNaN || newCost < 0 ||
        newSelling.isNaN || newSelling < 0) {
      _showError('Revisa los precios ingresados');
      return;
    }

    final oldCost = (product['cost_price'] as num?)?.toDouble() ?? 0;
    final oldSelling = (product['selling_price'] as num?)?.toDouble() ?? 0;
    final costChanged = (newCost - oldCost).abs() > 0.000001;
    final sellingChanged = (newSelling - oldSelling).abs() > 0.000001;
    final shouldRegisterExpense =
        widget.userRole == 'admin' && _registerExpense;
    final computedTotal = amount * newCost;

    _unfocusFields();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (confirmationContext) => AlertDialog(
        title: const Text('Confirmar reabastecimiento'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Producto: ${product['name'] ?? 'Sin nombre'}'),
              const SizedBox(height: 8),
              Text('Unidades a sumar: +$amount'),
              Text('Stock: $currentStock → ${currentStock + amount}'),
              const SizedBox(height: 8),
              Text(_priceSummary('Precio de costo', _costController,
                  product['cost_price'])),
              Text(_priceSummary('Precio de venta', _sellingController,
                  product['selling_price'])),
              const SizedBox(height: 8),
              Text(
                shouldRegisterExpense
                    ? 'Se registrará un egreso en Finanzas por '
                        '\$${computedTotal.toStringAsFixed(2)}.'
                    : 'No se registrará ningún egreso en Finanzas.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(confirmationContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(confirmationContext).pop(true),
            child: const Text('Confirmar ingreso'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;
    _unfocusFields();
    setState(() => _isRestocking = true);

    try {
      await widget.supabase.rpc(
        'restock_product',
        params: {
          'p_product_id': product['id'],
          'p_quantity': amount,
          'p_new_cost_price': costChanged ? newCost : null,
          'p_new_selling_price': sellingChanged ? newSelling : null,
          'p_register_expense': shouldRegisterExpense,
          'p_expense_category': 'Inventario',
        },
      );

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isRestocking = false);
      _showError('Error al reabastecer producto: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentStock =
        (_selectedProduct?['stock'] as num?)?.toInt() ?? 0;
    final quantity = int.tryParse(_quantityController.text.trim()) ?? 0;
    final newStock = currentStock + quantity;
    final costPrice = _parsePrice(_costController.text);
    final safeCost = costPrice.isNaN ? 0.0 : costPrice;
    final totalCost = quantity * safeCost;

    final filteredProducts = widget.products.where((product) {
      final name = (product['name'] as String? ?? '').toLowerCase();
      return name.contains(_searchQuery.toLowerCase());
    }).toList();

    // AlertDialog ya gestiona los viewInsets del teclado mediante su ruta.
    // No añadimos un segundo AnimatedPadding para evitar doble reajuste.
    return AlertDialog(
          title: const Text('Reabastecer producto'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    decoration: InputDecoration(
                      labelText: 'Buscar producto',
                      hintText: 'Escribe el nombre del producto',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Limpiar búsqueda',
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                              icon: const Icon(Icons.clear),
                            ),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (value) =>
                        setState(() => _searchQuery = value),
                  ),
                  const SizedBox(height: 8),
                  if (filteredProducts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('No se encontraron productos'),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 180),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: filteredProducts.length,
                        itemBuilder: (context, index) {
                          final product = filteredProducts[index];
                          final stock =
                              (product['stock'] as num?)?.toInt() ?? 0;
                          final isSelected =
                              _selectedProduct?['id'] == product['id'];
                          return ListTile(
                            dense: true,
                            selected: isSelected,
                            leading: Icon(
                              isSelected
                                  ? Icons.radio_button_checked
                                  : Icons.inventory_2_outlined,
                            ),
                            title: Text(
                              product['name'] as String? ?? 'Sin nombre',
                            ),
                            subtitle: Text('Stock actual: $stock'),
                            onTap: () {
                              _unfocusFields();
                              setState(() {
                                _selectedProduct = product;
                                _fillPrices(product);
                                _quantityController.clear();
                                _searchController.text =
                                    product['name'] as String? ?? '';
                                _searchQuery = _searchController.text;
                              });
                            },
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (_selectedProduct != null) ...[
                    Text(
                      'Seleccionado: ${_selectedProduct!['name'] ?? 'Sin nombre'}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _quantityController,
                      focusNode: _quantityFocusNode,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Cantidad a agregar',
                        hintText: 'Ej. 10',
                        prefixIcon: Icon(Icons.add_box_outlined),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Stock actual: $currentStock uds'),
                            const SizedBox(height: 4),
                            Text(
                              'Nuevo stock: $newStock uds (+$quantity)',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _costController,
                      focusNode: _costFocusNode,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Precio de costo por unidad',
                        prefixText: '\$ ',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _sellingController,
                      focusNode: _sellingFocusNode,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Precio de venta por unidad',
                        prefixText: '\$ ',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (widget.userRole == 'admin') ...[
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _registerExpense,
                        title: const Text(
                          'Registrar costo del lote como egreso en Finanzas',
                        ),
                        subtitle: Text(
                          'Total estimado: \$${totalCost.toStringAsFixed(2)}',
                        ),
                        onChanged: (value) =>
                            setState(() => _registerExpense = value),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _isRestocking
                  ? null
                  : () {
                      _unfocusFields();
                      Navigator.of(context).pop(false);
                    },
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              onPressed: _isRestocking
                  ? null
                  : () => _continueRestock(
                        currentStock: currentStock,
                        quantity: quantity,
                      ),
              icon: _isRestocking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(_isRestocking ? 'Guardando...' : 'Continuar'),
            ),
          ],
        );
  }
}

