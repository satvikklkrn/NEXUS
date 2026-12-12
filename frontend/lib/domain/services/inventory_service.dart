import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';

class InventoryService {
  InventoryService(this._db);

  final VyaporaDatabase _db;

  Future<List<Product>> getProducts({
    String query = '',
    bool lowStockOnly = false,
  }) {
    return _db.inventory.getAll(query: query, lowStockOnly: lowStockOnly);
  }

  Future<List<Product>> getLowStockAlerts() {
    return _db.inventory.getAll(lowStockOnly: true);
  }

  Future<Product> addProduct({
    required String name,
    required String sku,
    required String category,
    required double sellingPrice,
    double? purchasePrice,
    required int currentStock,
    required int lowStockThreshold,
    required String unit,
  }) {
    return _db.inventory.add(
      name: name,
      sku: sku,
      category: category,
      sellingPrice: sellingPrice,
      purchasePrice: purchasePrice,
      currentStock: currentStock,
      lowStockThreshold: lowStockThreshold,
      unit: unit,
    );
  }

  Future<Product> updateProduct(Product updated) {
    return _db.inventory.update(updated);
  }

  Future<void> deleteProduct(String productId) {
    return _db.inventory.delete(productId);
  }

  Future<Product> adjustStock({
    required String productId,
    required int deltaQty,
    required String reason,
  }) async {
    if (deltaQty == 0) {
      throw ArgumentError('Stock adjustment quantity cannot be zero.');
    }
    final existing = await _db.inventory.getById(productId);
    if (existing == null) {
      throw StateError('Product does not exist.');
    }
    if (existing.currentStock + deltaQty < 0) {
      throw StateError(
        'Cannot reduce stock below 0 (available: ${existing.currentStock} ${existing.unit}).',
      );
    }
    return _db.inventory.adjustStock(
      productId: productId,
      deltaQty: deltaQty,
      reason: reason,
    );
  }
}

