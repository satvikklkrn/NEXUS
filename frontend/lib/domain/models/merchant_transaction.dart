enum TxType {
  sale('sale', 'Sale'),
  expense('expense', 'Expense'),
  creditGiven('credit_given', 'Credit Given'),
  creditReceived('credit_received', 'Credit Received');

  const TxType(this.value, this.label);
  final String value;
  final String label;

  static TxType fromValue(String raw) {
    return TxType.values.firstWhere(
      (e) => e.value == raw,
      orElse: () => TxType.sale,
    );
  }
}

enum SyncStatus {
  pending('pending'),
  synced('synced'),
  failed('failed'),
  conflict('conflict');

  const SyncStatus(this.value);
  final String value;

  static SyncStatus fromValue(String raw) {
    return SyncStatus.values.firstWhere(
      (e) => e.value == raw,
      orElse: () => SyncStatus.pending,
    );
  }
}

class MerchantTransaction {
  const MerchantTransaction({
    required this.clientTxId,
    required this.merchantId,
    required this.customerName,
    required this.txType,
    required this.amount,
    required this.paymentMethod,
    required this.notes,
    required this.version,
    required this.baseVersion,
    required this.syncStatus,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String clientTxId;
  final String merchantId;
  final String customerName;
  final TxType txType;
  final double amount;
  final String paymentMethod;
  final String notes;
  final int version;
  final int baseVersion;
  final SyncStatus syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  MerchantTransaction copyWith({
    String? customerName,
    TxType? txType,
    double? amount,
    String? paymentMethod,
    String? notes,
    int? version,
    int? baseVersion,
    SyncStatus? syncStatus,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) {
    return MerchantTransaction(
      clientTxId: clientTxId,
      merchantId: merchantId,
      customerName: customerName ?? this.customerName,
      txType: txType ?? this.txType,
      amount: amount ?? this.amount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      notes: notes ?? this.notes,
      version: version ?? this.version,
      baseVersion: baseVersion ?? this.baseVersion,
      syncStatus: syncStatus ?? this.syncStatus,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'client_tx_id': clientTxId,
      'merchant_id': merchantId,
      'customer_name': customerName,
      'tx_type': txType.value,
      'amount': amount,
      'payment_method': paymentMethod,
      'notes': notes,
      'version': version,
      'base_version': baseVersion,
      'sync_status': syncStatus.value,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
    };
  }

  Map<String, dynamic> toApiPayload() {
    return {
      'client_tx_id': clientTxId,
      'merchant_id': merchantId,
      'customer_name': customerName,
      'tx_type': txType.value,
      'amount': amount,
      'payment_method': paymentMethod,
      'notes': notes,
      'version': version,
      'base_version': baseVersion,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
    };
  }

  factory MerchantTransaction.fromMap(Map<String, dynamic> map) {
    return MerchantTransaction(
      clientTxId: map['client_tx_id'] as String,
      merchantId: map['merchant_id'] as String,
      customerName: (map['customer_name'] as String?) ?? 'Walk-in Customer',
      txType: TxType.fromValue(map['tx_type'] as String),
      amount: (map['amount'] as num).toDouble(),
      paymentMethod: (map['payment_method'] as String?) ?? 'cash',
      notes: (map['notes'] as String?) ?? '',
      version: (map['version'] as num?)?.toInt() ?? 1,
      baseVersion: (map['base_version'] as num?)?.toInt() ?? 0,
      syncStatus: SyncStatus.fromValue((map['sync_status'] as String?) ?? 'synced'),
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String).toUtc()
          : null,
    );
  }
}

