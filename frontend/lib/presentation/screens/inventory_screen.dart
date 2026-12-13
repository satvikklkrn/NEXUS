import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
  });

  final WorkspaceController workspace;
  final bool isDesktop;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  String _query = '';
  bool _lowStockOnly = false;

  Future<void> _openProductForm([Product? existing]) async {
    final strings = AppStrings.of(context);
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final skuCtrl = TextEditingController(text: existing?.sku ?? '');
    final catCtrl = TextEditingController(text: existing?.category ?? 'General');
    final priceCtrl = TextEditingController(
      text: existing != null ? existing.price.toStringAsFixed(2) : '',
    );
    final purchasePriceCtrl = TextEditingController(
      text: existing?.purchasePrice != null
          ? existing!.purchasePrice!.toStringAsFixed(2)
          : '',
    );
    final qtyCtrl = TextEditingController(
      text: existing != null ? '${existing.stockQty}' : '10',
    );
    final thresholdCtrl = TextEditingController(
      text:
          '${existing?.lowStockThreshold ?? widget.workspace.settings.defaultLowStockThreshold}',
    );
    final unitCtrl = TextEditingController(text: existing?.unit ?? 'unit');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          existing == null ? strings.t('add_item') : strings.t('edit_item'),
        ),
        content: SizedBox(
          width: 440,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: InputDecoration(labelText: strings.t('product_name_req')),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? strings.t('product_name_req') : null,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: skuCtrl,
                          decoration: InputDecoration(labelText: strings.t('sku_code')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: catCtrl,
                          decoration: InputDecoration(labelText: strings.t('category')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: priceCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: strings.t('selling_price_req'),
                            prefixText: '₹ ',
                          ),
                          validator: (v) {
                            final p = double.tryParse((v ?? '').trim());
                            if (p == null || p <= 0) return 'Invalid price';
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: purchasePriceCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Cost Price (optional)',
                            prefixText: '₹ ',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: unitCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Unit (e.g., kg, bag, bottle, pack)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (existing == null) ...[
                        Expanded(
                          child: TextFormField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Initial Stock *',
                            ),
                            validator: (v) {
                              final q = int.tryParse((v ?? '').trim());
                              if (q == null || q < 0) return 'Invalid qty';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: TextFormField(
                          controller: thresholdCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Alert When Stock Below *',
                          ),
                          validator: (v) {
                            final t = int.tryParse((v ?? '').trim());
                            if (t == null || t < 0) return 'Invalid threshold';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: Text(existing == null ? 'Add Product' : 'Save'),
          ),
        ],
      ),
    );

    if (saved != true || !mounted) return;
    final parsedPurchase = double.tryParse(purchasePriceCtrl.text.trim());
    try {
      if (existing == null) {
        await widget.workspace.addProduct(
          name: nameCtrl.text,
          sku: skuCtrl.text,
          category: catCtrl.text,
          price: double.parse(priceCtrl.text.trim()),
          purchasePrice: parsedPurchase,
          stockQty: int.parse(qtyCtrl.text.trim()),
          lowStockThreshold: int.parse(thresholdCtrl.text.trim()),
          unit: unitCtrl.text,
        );
      } else {
        await widget.workspace.updateProduct(
          existing,
          name: nameCtrl.text,
          sku: skuCtrl.text,
          category: catCtrl.text,
          price: double.parse(priceCtrl.text.trim()),
          purchasePrice: parsedPurchase,
          lowStockThreshold: int.parse(thresholdCtrl.text.trim()),
          unit: unitCtrl.text,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _deleteProduct(Product product) async {
    final ok = await confirmActionDialog(
      context,
      title: 'Delete Product?',
      message:
          'Remove ${product.name} from inventory? Past transaction history will be preserved.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await widget.workspace.deleteProduct(product.id);
  }

  Future<void> _openStockAdjustment(Product product) async {
    final formKey = GlobalKey<FormState>();
    final deltaCtrl = TextEditingController(text: '10');
    final reasonCtrl = TextEditingController(text: 'Supplier restock');
    var isAdd = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Adjust Stock • ${product.name}'),
          content: SizedBox(
            width: 400,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Add Stock (+)')),
                      ButtonSegment(value: false, label: Text('Reduce (-)')),
                    ],
                    selected: {isAdd},
                    onSelectionChanged: (s) => setDialogState(() => isAdd = s.first),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: deltaCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Quantity (${product.unit})',
                    ),
                    validator: (v) {
                      final q = int.tryParse((v ?? '').trim());
                      if (q == null || q <= 0) return 'Enter quantity > 0';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Reason (e.g., New delivery, Damaged)',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.of(ctx).pop(true);
                }
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;
    final qty = int.parse(deltaCtrl.text.trim());
    final delta = isAdd ? qty : -qty;

    final ok = await confirmActionDialog(
      context,
      title: 'Confirm Stock Adjustment',
      message:
          'Change ${product.name} stock by ${delta > 0 ? '+$delta' : '$delta'} ${product.unit}?',
    );
    if (!ok) return;

    await widget.workspace.adjustStock(
      productId: product.id,
      deltaQty: delta,
      reason: reasonCtrl.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final filtered = widget.workspace.products.where((p) {
      if (_lowStockOnly && !p.isLowStock) return false;
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.sku.toLowerCase().contains(q) ||
          p.category.toLowerCase().contains(q);
    }).toList();

    return Padding(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: strings.t('inventory_title'),
            subtitle:
                '${widget.workspace.products.length} • ${strings.tf('items_running_low', {'count': '${widget.workspace.lowStockProducts.length}'})}',
            trailing: FilledButton.icon(
              onPressed: () => _openProductForm(),
              icon: const Icon(Icons.add_box_outlined, size: 18),
              label: Text(strings.t('add_item')),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: widget.isDesktop ? 340 : double.infinity,
                child: TextField(
                  decoration: InputDecoration(
                    hintText: strings.t('search_products_hint'),
                    prefixIcon: const Icon(Icons.search),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              FilterChip(
                selected: _lowStockOnly,
                label: Text(strings.t('low_stock_only')),
                onSelected: (v) => setState(() => _lowStockOnly = v),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: filtered.isEmpty
                ? EmptyStateCard(
                    icon: Icons.inventory_2_outlined,
                    title: strings.t('no_products_found'),
                    message: strings.t('inventory_sub'),
                    actionLabel: strings.t('add_item'),
                    onAction: () => _openProductForm(),
                  )
                : widget.isDesktop
                    ? Card(
                        child: SingleChildScrollView(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columns: const [
                                DataColumn(label: Text('Product')),
                                DataColumn(label: Text('SKU')),
                                DataColumn(label: Text('Category')),
                                DataColumn(label: Text('Price')),
                                DataColumn(label: Text('Stock')),
                                DataColumn(label: Text('Status')),
                                DataColumn(label: Text('Actions')),
                              ],
                              rows: filtered
                                  .map(
                                    (p) => DataRow(
                                      cells: [
                                        DataCell(Text(p.name)),
                                        DataCell(Text(p.sku)),
                                        DataCell(Text(p.category)),
                                        DataCell(Text(currency.format(p.price))),
                                        DataCell(Text('${p.stockQty} ${p.unit}')),
                                        DataCell(_StockPill(isLow: p.isLowStock)),
                                        DataCell(
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              TextButton(
                                                onPressed: () =>
                                                    _openStockAdjustment(p),
                                                child: const Text('Adjust'),
                                              ),
                                              IconButton(
                                                tooltip: 'Edit',
                                                onPressed: () =>
                                                    _openProductForm(p),
                                                icon: const Icon(
                                                  Icons.edit_outlined,
                                                  size: 18,
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Delete',
                                                onPressed: () =>
                                                    _deleteProduct(p),
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 18,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final p = filtered[index];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          p.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                      ),
                                      _StockPill(isLow: p.isLowStock),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${p.sku} • ${p.category} • ${currency.format(p.price)} / ${p.unit}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: VyaPoraTheme.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        'In Stock: ${p.stockQty} ${p.unit}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          OutlinedButton(
                                            onPressed: () =>
                                                _openStockAdjustment(p),
                                            child: const Text('Add / Remove Stock'),
                                          ),
                                          IconButton(
                                            tooltip: 'Edit Item',
                                            onPressed: () => _openProductForm(p),
                                            icon: const Icon(Icons.edit_outlined),
                                          ),
                                          IconButton(
                                            tooltip: 'Remove Item',
                                            onPressed: () => _deleteProduct(p),
                                            icon: const Icon(Icons.delete_outline),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _StockPill extends StatelessWidget {
  const _StockPill({required this.isLow});
  final bool isLow;

  @override
  Widget build(BuildContext context) {
    final color = isLow ? VyaPoraTheme.dangerRed : VyaPoraTheme.accentTeal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        isLow ? 'Low Stock' : 'In Stock',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

