enum LocalTxType {
  creditSale('credit_sale', 'Credit Sale'),
  cashSale('cash_sale', 'Cash Sale'),
  payment('payment', 'Payment'),
  stockAdjustment('stock_adjustment', 'Stock Adjustment'),
  reversal('reversal', 'Reversal / Adjustment');

  const LocalTxType(this.value, this.label);
  final String value;
  final String label;

  static LocalTxType fromValue(String raw) {
    return LocalTxType.values.firstWhere(
      (e) => e.value == raw,
      orElse: () => LocalTxType.cashSale,
    );
  }
}

class Customer {
  const Customer({
    required this.id,
    required this.name,
    required this.phone,
    this.address = '',
    required this.outstandingBalance,
    required this.totalCreditGiven,
    required this.totalPaid,
    this.version = 1,
    required this.createdAt,
    required this.updatedAt,
    required this.lastActivityAt,
    this.notes = '',
  });

  final String id;
  final String name;
  final String phone;
  final String address;
  final double outstandingBalance;
  final double totalCreditGiven;
  final double totalPaid;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime lastActivityAt;
  final String notes;

  double get totalCredit => totalCreditGiven;

  Customer copyWith({
    String? name,
    String? phone,
    String? address,
    double? outstandingBalance,
    double? totalCreditGiven,
    double? totalPaid,
    int? version,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastActivityAt,
    String? notes,
  }) {
    return Customer(
      id: id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      outstandingBalance: outstandingBalance ?? this.outstandingBalance,
      totalCreditGiven: totalCreditGiven ?? this.totalCreditGiven,
      totalPaid: totalPaid ?? this.totalPaid,
      version: version ?? this.version,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastActivityAt: lastActivityAt ?? this.lastActivityAt,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'address': address,
      'total_credit': totalCreditGiven,
      'total_paid': totalPaid,
      'outstanding_balance': outstandingBalance,
      'notes': notes,
      'version': version,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'last_activity_at': lastActivityAt.toUtc().toIso8601String(),
    };
  }

  factory Customer.fromMap(Map<String, dynamic> map) {
    final created = DateTime.parse(map['created_at'] as String).toUtc();
    final updated = DateTime.parse(map['updated_at'] as String).toUtc();
    final lastAct = map['last_activity_at'] != null
        ? DateTime.parse(map['last_activity_at'] as String).toUtc()
        : updated;
    return Customer(
      id: map['id'] as String,
      name: map['name'] as String,
      phone: map['phone'] as String,
      address: (map['address'] as String?) ?? '',
      totalCreditGiven: (map['total_credit'] as num?)?.toDouble() ?? 0.0,
      totalPaid: (map['total_paid'] as num?)?.toDouble() ?? 0.0,
      outstandingBalance:
          (map['outstanding_balance'] as num?)?.toDouble() ?? 0.0,
      notes: (map['notes'] as String?) ?? '',
      version: (map['version'] as num?)?.toInt() ?? 1,
      createdAt: created,
      updatedAt: updated,
      lastActivityAt: lastAct,
    );
  }
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.sku,
    required this.category,
    required this.price,
    this.purchasePrice,
    required this.stockQty,
    required this.lowStockThreshold,
    required this.unit,
    this.version = 1,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String sku;
  final String category;
  final double price;
  final double? purchasePrice;
  final int stockQty;
  final int lowStockThreshold;
  final String unit;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;

  double get sellingPrice => price;
  int get currentStock => stockQty;
  bool get isLowStock => stockQty <= lowStockThreshold;

  Product copyWith({
    String? name,
    String? sku,
    String? category,
    double? price,
    double? purchasePrice,
    int? stockQty,
    int? lowStockThreshold,
    String? unit,
    int? version,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Product(
      id: id,
      name: name ?? this.name,
      sku: sku ?? this.sku,
      category: category ?? this.category,
      price: price ?? this.price,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      stockQty: stockQty ?? this.stockQty,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      unit: unit ?? this.unit,
      version: version ?? this.version,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'sku': sku,
      'category': category,
      'selling_price': price,
      'purchase_price': purchasePrice,
      'current_stock': stockQty,
      'low_stock_threshold': lowStockThreshold,
      'unit': unit,
      'version': version,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory Product.fromMap(Map<String, dynamic> map) {
    return Product(
      id: map['id'] as String,
      name: map['name'] as String,
      sku: (map['sku'] as String?) ?? '',
      category: (map['category'] as String?) ?? 'General',
      price: (map['selling_price'] as num).toDouble(),
      purchasePrice: (map['purchase_price'] as num?)?.toDouble(),
      stockQty: (map['current_stock'] as num?)?.toInt() ?? 0,
      lowStockThreshold: (map['low_stock_threshold'] as num?)?.toInt() ?? 5,
      unit: (map['unit'] as String?) ?? 'unit',
      version: (map['version'] as num?)?.toInt() ?? 1,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
    );
  }
}

class LocalTransaction {
  const LocalTransaction({
    required this.id,
    required this.txType,
    this.customerId,
    required this.customerName,
    required this.itemDetails,
    required this.totalAmount,
    required this.paymentAmount,
    required this.paymentMethod,
    required this.timestamp,
    this.notes = '',
    this.syncStatus = 'pending',
    this.submissionId,
  });

  final String id;
  final LocalTxType txType;
  final String? customerId;
  final String customerName;
  final String itemDetails;
  final double totalAmount;
  final double paymentAmount;
  final String paymentMethod;
  final DateTime timestamp;
  final String notes;
  final String syncStatus;
  final String? submissionId;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'tx_type': txType.value,
      'customer_id': customerId,
      'customer_name': customerName,
      'item_details': itemDetails,
      'total_amount': totalAmount,
      'payment_amount': paymentAmount,
      'payment_method': paymentMethod,
      'timestamp': timestamp.toUtc().toIso8601String(),
      'notes': notes,
      'sync_status': syncStatus,
      'submission_id': submissionId,
    };
  }

  factory LocalTransaction.fromMap(Map<String, dynamic> map) {
    return LocalTransaction(
      id: map['id'] as String,
      txType: LocalTxType.fromValue(map['tx_type'] as String),
      customerId: map['customer_id'] as String?,
      customerName: (map['customer_name'] as String?) ?? 'Walk-in Customer',
      itemDetails: (map['item_details'] as String?) ?? '',
      totalAmount: (map['total_amount'] as num).toDouble(),
      paymentAmount: (map['payment_amount'] as num).toDouble(),
      paymentMethod: (map['payment_method'] as String?) ?? 'cash',
      timestamp: DateTime.parse(map['timestamp'] as String).toUtc(),
      notes: (map['notes'] as String?) ?? '',
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
      submissionId: map['submission_id'] as String?,
    );
  }
}

class TransactionHistoryEntry {
  const TransactionHistoryEntry({
    required this.id,
    required this.relatedTransactionId,
    required this.actionType,
    required this.previousValue,
    required this.newValue,
    required this.timestamp,
    this.relatedEntityId = '',
    this.description = '',
  });

  final String id;
  final String relatedTransactionId;
  final String actionType;
  final String previousValue;
  final String newValue;
  final DateTime timestamp;
  final String relatedEntityId;
  final String description;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'related_transaction_id': relatedTransactionId,
      'action_type': actionType,
      'previous_value': previousValue,
      'new_value': newValue,
      'timestamp': timestamp.toUtc().toIso8601String(),
      'related_entity_id': relatedEntityId,
      'description': description,
    };
  }

  factory TransactionHistoryEntry.fromMap(Map<String, dynamic> map) {
    return TransactionHistoryEntry(
      id: map['id'] as String,
      relatedTransactionId: map['related_transaction_id'] as String,
      actionType: map['action_type'] as String,
      previousValue: (map['previous_value'] as String?) ?? '',
      newValue: (map['new_value'] as String?) ?? '',
      timestamp: DateTime.parse(map['timestamp'] as String).toUtc(),
      relatedEntityId: (map['related_entity_id'] as String?) ?? '',
      description: (map['description'] as String?) ?? '',
    );
  }
}

class StockMovement {
  const StockMovement({
    required this.id,
    required this.productId,
    required this.productName,
    required this.deltaQty,
    required this.reason,
    required this.timestamp,
    required this.syncLabel,
  });

  final String id;
  final String productId;
  final String productName;
  final int deltaQty;
  final String reason;
  final DateTime timestamp;
  final String syncLabel;
}

class BillLineItem {
  const BillLineItem({
    required this.product,
    required this.quantity,
  });

  final Product product;
  final int quantity;

  double get lineTotal => product.price * quantity;
}

class DashboardSummary {
  const DashboardSummary({
    required this.todaysSales,
    required this.totalSales,
    required this.totalPaymentsCollected,
    required this.totalOutstandingCredit,
    required this.totalProducts,
    required this.lowStockCount,
    required this.totalCustomers,
  });

  final double todaysSales;
  final double totalSales;
  final double totalPaymentsCollected;
  final double totalOutstandingCredit;
  final int totalProducts;
  final int lowStockCount;
  final int totalCustomers;
}

class MerchantSettings {
  const MerchantSettings({
    required this.ownerName,
    required this.businessName,
    required this.phone,
    required this.gstNumber,
    required this.upiId,
    required this.defaultLowStockThreshold,
    required this.autoSyncOnReconnect,
    required this.lowStockAlertsEnabled,
  });

  final String ownerName;
  final String businessName;
  final String phone;
  final String gstNumber;
  final String upiId;
  final int defaultLowStockThreshold;
  final bool autoSyncOnReconnect;
  final bool lowStockAlertsEnabled;

  MerchantSettings copyWith({
    String? ownerName,
    String? businessName,
    String? phone,
    String? gstNumber,
    String? upiId,
    int? defaultLowStockThreshold,
    bool? autoSyncOnReconnect,
    bool? lowStockAlertsEnabled,
  }) {
    return MerchantSettings(
      ownerName: ownerName ?? this.ownerName,
      businessName: businessName ?? this.businessName,
      phone: phone ?? this.phone,
      gstNumber: gstNumber ?? this.gstNumber,
      upiId: upiId ?? this.upiId,
      defaultLowStockThreshold:
          defaultLowStockThreshold ?? this.defaultLowStockThreshold,
      autoSyncOnReconnect: autoSyncOnReconnect ?? this.autoSyncOnReconnect,
      lowStockAlertsEnabled:
          lowStockAlertsEnabled ?? this.lowStockAlertsEnabled,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'owner_name': ownerName,
      'business_name': businessName,
      'phone': phone,
      'gst_number': gstNumber,
      'upi_id': upiId,
      'default_low_stock_threshold': defaultLowStockThreshold,
      'auto_sync_on_reconnect': autoSyncOnReconnect ? 1 : 0,
      'low_stock_alerts_enabled': lowStockAlertsEnabled ? 1 : 0,
    };
  }

  factory MerchantSettings.fromMap(Map<String, dynamic> map) {
    return MerchantSettings(
      ownerName: (map['owner_name'] as String?) ?? 'Merchant Owner',
      businessName: (map['business_name'] as String?) ?? 'Vya.pora Store',
      phone: (map['phone'] as String?) ?? '',
      gstNumber: (map['gst_number'] as String?) ?? '',
      upiId: (map['upi_id'] as String?) ?? '',
      defaultLowStockThreshold:
          (map['default_low_stock_threshold'] as num?)?.toInt() ?? 8,
      autoSyncOnReconnect: (map['auto_sync_on_reconnect'] as num?)?.toInt() != 0,
      lowStockAlertsEnabled:
          (map['low_stock_alerts_enabled'] as num?)?.toInt() != 0,
    );
  }

  static const MerchantSettings defaults = MerchantSettings(
    ownerName: 'Merchant Owner',
    businessName: 'My Vya.pora Store',
    phone: '',
    gstNumber: '',
    upiId: '',
    defaultLowStockThreshold: 8,
    autoSyncOnReconnect: true,
    lowStockAlertsEnabled: true,
  );
}
