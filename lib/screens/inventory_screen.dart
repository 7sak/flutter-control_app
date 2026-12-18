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

    // Cargar productos y rol al iniciar la pantalla.
    _loadProducts();
    _loadUserRole();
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

  /// Obtiene el rol del usuario autenticado. Por seguridad, el valor
  /// predeterminado se mantiene como `worker` si no puede consultarse.
  Future<void> _loadUserRole() async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('role')
          .eq('id', userId)
          .maybeSingle();

      if (!mounted) return;
      setState(() {
        _userRole = profile?['role'] as String? ?? 'worker';
      });
    } catch (_) {
      // Mantener el rol restrictivo por defecto si falla la consulta.
      if (!mounted) return;
      setState(() {
        _userRole = 'worker';
      });
    }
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

  /// Cargar productos desde Supabase.
  /// Ordena por fecha de creación descendente (más recientes primero),
  /// y luego aplica el orden en memoria que el usuario haya elegido.
  Future<void> _loadProducts() async {
    try {
      setState(() {
        _isLoading = true;
      });

      final response = await _supabase
          .from('products')
          .select('*')
          .order('created_at', ascending: false);

      setState(() {
        _products = List<Map<String, dynamic>>.from(response);
        _applySort();
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });

      if (mounted) {
        _showErrorSnackBar('Error al cargar productos: $e');
      }
    }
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

  /// Abre el flujo de reabastecimiento para un producto existente.
  Future<void> _showRestockDialog({Map<String, dynamic>? initialProduct}) async {
    if (_products.isEmpty) {
      _showErrorSnackBar('No hay productos disponibles para reabastecer');
      return;
    }

    Map<String, dynamic>? selectedProduct = initialProduct;
    final searchController = TextEditingController();
    final quantityController = TextEditingController();
    final costController = TextEditingController();
    final sellingController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    String searchText = '';
    bool showProductList = false;
    bool registerExpense = false;
    bool isRestocking = false;

    String priceText(dynamic value) {
      final number = (value as num?)?.toDouble() ?? 0;
      return number.toStringAsFixed(2);
    }

    if (selectedProduct != null) {
      costController.text = priceText(selectedProduct['cost_price']);
      sellingController.text = priceText(selectedProduct['selling_price']);
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      enableDrag: false,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final int currentStock =
                (selectedProduct?['stock'] as num?)?.toInt() ?? 0;
            final int quantity = int.tryParse(quantityController.text) ?? 0;
            final double costPrice =
                double.tryParse(costController.text.trim()) ?? 0;
            final double sellingPrice =
                double.tryParse(sellingController.text.trim()) ?? 0;
            final double expenseTotal = quantity * costPrice;

            final filteredProducts = _products.where((product) {
              final name = (product['name'] as String? ?? '').toLowerCase();
              return name.contains(searchText.toLowerCase());
            }).toList();

            Future<void> confirmRestock() async {
              if (selectedProduct == null ||
                  !formKey.currentState!.validate()) {
                return;
              }

              final int amount = int.parse(quantityController.text.trim());
              final int newStock = currentStock + amount;
              final double oldCost =
                  (selectedProduct!['cost_price'] as num?)?.toDouble() ?? 0;
              final double oldSelling =
                  (selectedProduct!['selling_price'] as num?)?.toDouble() ?? 0;
              final bool costChanged = (costPrice - oldCost).abs() > 0.000001;
              final bool sellingChanged =
                  (sellingPrice - oldSelling).abs() > 0.000001;
              final bool shouldRegisterExpense =
                  _userRole == 'admin' && registerExpense;

              final priceChanges = <String>[];
              if (costChanged) {
                priceChanges.add(
                  'Costo: \$${oldCost.toStringAsFixed(2)} → \$${costPrice.toStringAsFixed(2)}',
                );
              }
              if (sellingChanged) {
                priceChanges.add(
                  'Venta: \$${oldSelling.toStringAsFixed(2)} → \$${sellingPrice.toStringAsFixed(2)}',
                );
              }

              final confirmed = await showDialog<bool>(
                context: sheetContext,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Confirmar reabastecimiento'),
                  content: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Producto: ${selectedProduct!['name'] ?? 'Sin nombre'}',
                        ),
                        const SizedBox(height: 8),
                        Text('Unidades a sumar: +$amount'),
                        Text('Cambio de stock: $currentStock → $newStock'),
                        const SizedBox(height: 8),
                        Text(
                          priceChanges.isEmpty
                              ? 'Precios: sin cambios'
                              : 'Cambios de precios:\n${priceChanges.join('\n')}',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          shouldRegisterExpense
                              ? 'Se registrará un egreso en Finanzas por \$${expenseTotal.toStringAsFixed(2)}.'
                              : 'No se registrará ningún egreso en Finanzas.',
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      child: const Text('Confirmar ingreso'),
                    ),
                  ],
                ),
              );

              if (confirmed != true || !mounted) return;

              setModalState(() {
                isRestocking = true;
              });

              try {
                await _supabase.rpc(
                  'restock_product',
                  params: {
                    'p_product_id': selectedProduct!['id'],
                    'p_quantity': amount,
                    'p_new_cost_price': costChanged ? costPrice : null,
                    'p_new_selling_price':
                        sellingChanged ? sellingPrice : null,
                    'p_register_expense': shouldRegisterExpense,
                    'p_expense_category': 'Inventario',
                  },
                );

                // 1. Cerrar el modal verificando el mounted propio de sheetContext
                if (sheetContext.mounted) {
                  Navigator.of(sheetContext).pop();
                }
                // 2. Recargar la lista de productos
                await _loadProducts();
                // 3. Mostrar el SnackBar verificando el mounted de la pantalla (State)
                if (!mounted) return;
                  _showSuccessSnackBar(
                    'Reabastecimiento de $amount unidades realizado correctamente',
                  );
              } 

              catch (error) {
                if (!mounted) return;
                setModalState(() {
                  isRestocking = false;
                });
                _showErrorSnackBar('Error al reabastecer producto: $error');
              }
            }

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.90,
              minChildSize: 0.55,
              maxChildSize: 0.95,
              shouldCloseOnMinExtent: true,
              builder: (context, scrollController) {
                return Padding(
                  padding: EdgeInsets.only(
                    left: 20,
                    right: 20,
                    top: 8,
                    bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                  ),
                  child: ListView(
                    controller: scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      Text(
                        'Reabastecer inventario',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: searchController,
                        enabled: !isRestocking,
                        decoration: InputDecoration(
                          labelText: 'Buscar o cambiar producto',
                          hintText: 'Toca para ver los productos',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: searchController.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Limpiar búsqueda',
                                  onPressed: isRestocking
                                      ? null
                                      : () {
                                          searchController.clear();
                                          setModalState(() {
                                            searchText = '';
                                            showProductList = true;
                                          });
                                        },
                                  icon: const Icon(Icons.close),
                                ),
                          border: const OutlineInputBorder(),
                        ),
                        onTap: () {
                          setModalState(() {
                            showProductList = true;
                          });
                        },
                        onChanged: (value) {
                          setModalState(() {
                            searchText = value;
                            showProductList = true;
                          });
                        },
                      ),
                      const SizedBox(height: 8),
                      if (selectedProduct != null)
                        InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Producto seleccionado',
                            border: OutlineInputBorder(),
                          ),
                          child: Text(
                            '${selectedProduct!['name']} — Stock actual: $currentStock',
                          ),
                        ),
                      if (showProductList && filteredProducts.isNotEmpty)
                        ...filteredProducts.map((product) {
                          final stock =
                              (product['stock'] as num?)?.toInt() ?? 0;
                          final isSelected =
                              selectedProduct?['id'] == product['id'];
                          return ListTile(
                            dense: true,
                            selected: isSelected,
                            leading:
                                const Icon(Icons.inventory_2_outlined),
                            title: Text(
                              product['name'] as String? ?? 'Sin nombre',
                            ),
                            subtitle: Text('Stock actual: $stock'),
                            trailing: isSelected
                                ? const Icon(Icons.check)
                                : null,
                            onTap: isRestocking
                                ? null
                                : () {
                                    setModalState(() {
                                      selectedProduct = product;
                                      costController.text =
                                          priceText(product['cost_price']);
                                      sellingController.text =
                                          priceText(product['selling_price']);
                                      searchController.clear();
                                      searchText = '';
                                      showProductList = false;
                                    });
                                    FocusScope.of(context).unfocus();
                                  },
                          );
                        })
                      else if (showProductList)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text('No se encontraron productos.'),
                        ),
                      const SizedBox(height: 12),
                      Form(
                        key: formKey,
                        child: Column(
                          children: [
                            TextFormField(
                              controller: quantityController,
                              enabled: !isRestocking,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Cantidad a agregar',
                                prefixIcon: Icon(Icons.add_box_outlined),
                                suffixText: 'unidades',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (_) => setModalState(() {}),
                              validator: (value) {
                                final parsed =
                                    int.tryParse(value?.trim() ?? '');
                                if (parsed == null || parsed <= 0) {
                                  return 'Ingresa una cantidad entera mayor que 0';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            Card(
                              color: Theme.of(context)
                                  .colorScheme
                                  .secondaryContainer
                                  .withValues(alpha: 0.55),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Vista previa del stock',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall,
                                    ),
                                    const SizedBox(height: 6),
                                    Text('Stock actual: $currentStock uds'),
                                    Text(
                                      'Nuevo stock: ${currentStock + quantity} uds (+$quantity)',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: costController,
                              enabled: !isRestocking,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Precio de costo por unidad',
                                prefixText: '\$ ',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (_) => setModalState(() {}),
                              validator: (value) {
                                final parsed =
                                    double.tryParse(value?.trim() ?? '');
                                if (parsed == null || parsed < 0) {
                                  return 'Ingresa un precio válido (0 o mayor)';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: sellingController,
                              enabled: !isRestocking,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Precio de venta por unidad',
                                prefixText: '\$ ',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (_) => setModalState(() {}),
                              validator: (value) {
                                final parsed =
                                    double.tryParse(value?.trim() ?? '');
                                if (parsed == null || parsed < 0) {
                                  return 'Ingresa un precio válido (0 o mayor)';
                                }
                                return null;
                              },
                            ),
                          ],
                        ),
                      ),
                      if (_userRole == 'admin') ...[
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: registerExpense,
                          onChanged: isRestocking
                              ? null
                              : (value) {
                                  setModalState(() {
                                    registerExpense = value;
                                  });
                                },
                          title: const Text(
                            'Registrar costo del lote como egreso en Finanzas',
                          ),
                          subtitle: Text(
                            'Total del lote: \$${expenseTotal.toStringAsFixed(2)}',
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: isRestocking || selectedProduct == null
                            ? null
                            : confirmRestock,
                        icon: isRestocking
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check),
                        label: Text(
                          isRestocking ? 'Procesando...' : 'Continuar',
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );

    searchController.dispose();
    quantityController.dispose();
    costController.dispose();
    sellingController.dispose();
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
      // Acciones separadas para crear y reabastecer productos.
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'restockProductFab',
            onPressed: _products.isEmpty
                ? null
                : () => _showRestockDialog(),
            icon: const Icon(Icons.add_box),
            label: const Text('Reabastecer'),
          ),
          const SizedBox(height: 12),
          FloatingActionButton.extended(
            heroTag: 'addProductFab',
            onPressed: _showAddProductDialog,
            icon: const Icon(Icons.add),
            label: const Text('Nuevo Producto'),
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
              padding: const EdgeInsets.all(12),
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
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                ),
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
