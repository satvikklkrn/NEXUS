import 'merchant_transaction.dart';

class SyncQueueItem {
  const SyncQueueItem({
    required this.clientTxId,
    required this.action,
    required this.enqueuedAt,
    this.retryCount = 0,
  });

  final String clientTxId;
  final String action; // 'upsert' | 'delete'
  final DateTime enqueuedAt;
  final int retryCount;

  Map<String, dynamic> toMap() {
    return {
      'client_tx_id': clientTxId,
      'action': action,
      'enqueued_at': enqueuedAt.toUtc().toIso8601String(),
      'retry_count': retryCount,
    };
  }

  factory SyncQueueItem.fromMap(Map<String, dynamic> map) {
    return SyncQueueItem(
      clientTxId: map['client_tx_id'] as String,
      action: map['action'] as String,
      enqueuedAt: DateTime.parse(map['enqueued_at'] as String).toUtc(),
      retryCount: (map['retry_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class SyncConflict {
  const SyncConflict({
    required this.clientTxId,
    required this.reason,
    required this.clientRecord,
    required this.serverRecord,
  });

  final String clientTxId;
  final String reason;
  final MerchantTransaction clientRecord;
  final MerchantTransaction serverRecord;

  Map<String, dynamic> toMap() {
    return {
      'client_tx_id': clientTxId,
      'reason': reason,
      'client_record': clientRecord.toMap(),
      'server_record': serverRecord.toMap(),
    };
  }

  factory SyncConflict.fromMap(Map<String, dynamic> map) {
    return SyncConflict(
      clientTxId: map['client_tx_id'] as String,
      reason: map['reason'] as String,
      clientRecord: MerchantTransaction.fromMap(
        Map<String, dynamic>.from(map['client_record'] as Map),
      ),
      serverRecord: MerchantTransaction.fromMap(
        Map<String, dynamic>.from(map['server_record'] as Map),
      ),
    );
  }
}

class SyncSummary {
  const SyncSummary({
    required this.pushedCount,
    required this.duplicateCount,
    required this.pulledCount,
    required this.conflictCount,
    required this.lastSyncedAt,
    this.errorMessage,
  });

  final int pushedCount;
  final int duplicateCount;
  final int pulledCount;
  final int conflictCount;
  final DateTime? lastSyncedAt;
  final String? errorMessage;

  bool get hasError => errorMessage != null;
}

