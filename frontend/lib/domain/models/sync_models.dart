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

  factory SyncSummary.fromMap(Map<String, dynamic> map) {
    return SyncSummary(
      pushedCount: (map['pushed_count'] as num?)?.toInt() ?? 0,
      duplicateCount: (map['duplicate_count'] as num?)?.toInt() ?? 0,
      pulledCount: (map['pulled_count'] as num?)?.toInt() ?? 0,
      conflictCount: (map['conflict_count'] as num?)?.toInt() ?? 0,
      lastSyncedAt: map['last_synced_at'] != null
          ? DateTime.parse(map['last_synced_at'] as String).toUtc()
          : null,
      errorMessage: map['error_message'] as String?,
    );
  }
}

enum OutboxStatus {
  pending('pending'),
  syncing('syncing'),
  synced('synced'),
  failed('failed'),
  conflict('conflict');

  const OutboxStatus(this.value);
  final String value;

  static OutboxStatus fromValue(String raw) {
    return OutboxStatus.values.firstWhere(
      (e) => e.value == raw,
      orElse: () => OutboxStatus.pending,
    );
  }
}

class OutboxOperation {
  const OutboxOperation({
    required this.operationId,
    required this.entityId,
    required this.entityType,
    required this.operationType,
    required this.deviceId,
    required this.userId,
    required this.clientTimestamp,
    required this.localSequence,
    required this.payload,
    this.status = OutboxStatus.pending,
    this.retryCount = 0,
    this.lastError,
    this.serverAckAt,
  });

  final String operationId;
  final String entityId;
  final String entityType;
  final String operationType;
  final String deviceId;
  final String userId;
  final DateTime clientTimestamp;
  final int localSequence;
  final Map<String, dynamic> payload;
  final OutboxStatus status;
  final int retryCount;
  final String? lastError;
  final DateTime? serverAckAt;

  OutboxOperation copyWith({
    OutboxStatus? status,
    int? retryCount,
    String? lastError,
    bool clearError = false,
    DateTime? serverAckAt,
  }) {
    return OutboxOperation(
      operationId: operationId,
      entityId: entityId,
      entityType: entityType,
      operationType: operationType,
      deviceId: deviceId,
      userId: userId,
      clientTimestamp: clientTimestamp,
      localSequence: localSequence,
      payload: payload,
      status: status ?? this.status,
      retryCount: retryCount ?? this.retryCount,
      lastError: clearError ? null : (lastError ?? this.lastError),
      serverAckAt: serverAckAt ?? this.serverAckAt,
    );
  }

  Map<String, dynamic> toApiJson() {
    return {
      'operation_id': operationId,
      'entity_id': entityId,
      'entity_type': entityType,
      'operation_type': operationType,
      'device_id': deviceId,
      'user_id': userId,
      'client_timestamp': clientTimestamp.toUtc().toIso8601String(),
      'local_sequence': localSequence,
      'payload': payload,
    };
  }

  Map<String, dynamic> toMap() {
    return {
      'operation_id': operationId,
      'entity_id': entityId,
      'entity_type': entityType,
      'operation_type': operationType,
      'device_id': deviceId,
      'user_id': userId,
      'client_timestamp': clientTimestamp.toUtc().toIso8601String(),
      'local_sequence': localSequence,
      'payload': payload,
      'status': status.value,
      'retry_count': retryCount,
      'last_error': lastError,
      'server_ack_at': serverAckAt?.toUtc().toIso8601String(),
    };
  }

  factory OutboxOperation.fromMap(Map<String, dynamic> map) {
    return OutboxOperation(
      operationId: map['operation_id'] as String,
      entityId: map['entity_id'] as String,
      entityType: map['entity_type'] as String,
      operationType: map['operation_type'] as String,
      deviceId: map['device_id'] as String,
      userId: map['user_id'] as String,
      clientTimestamp: DateTime.parse(map['client_timestamp'] as String).toUtc(),
      localSequence: (map['local_sequence'] as num).toInt(),
      payload: Map<String, dynamic>.from(map['payload'] as Map),
      status: OutboxStatus.fromValue((map['status'] as String?) ?? 'pending'),
      retryCount: (map['retry_count'] as num?)?.toInt() ?? 0,
      lastError: map['last_error'] as String?,
      serverAckAt: map['server_ack_at'] != null
          ? DateTime.parse(map['server_ack_at'] as String).toUtc()
          : null,
    );
  }
}

class EntityConflictRecord {
  const EntityConflictRecord({
    required this.id,
    required this.merchantId,
    required this.entityId,
    required this.entityType,
    required this.conflictingField,
    required this.localVersion,
    required this.serverVersion,
    required this.deviceId,
    required this.localPayload,
    required this.serverPayload,
    required this.resolutionStatus,
    this.resolutionDetails = '',
    required this.createdAt,
    this.resolvedAt,
  });

  final String id;
  final String merchantId;
  final String entityId;
  final String entityType;
  final String conflictingField;
  final int localVersion;
  final int serverVersion;
  final String deviceId;
  final Map<String, dynamic> localPayload;
  final Map<String, dynamic> serverPayload;
  final String resolutionStatus;
  final String resolutionDetails;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'merchant_id': merchantId,
      'entity_id': entityId,
      'entity_type': entityType,
      'conflicting_field': conflictingField,
      'local_version': localVersion,
      'server_version': serverVersion,
      'device_id': deviceId,
      'local_payload': localPayload,
      'server_payload': serverPayload,
      'resolution_status': resolutionStatus,
      'resolution_details': resolutionDetails,
      'created_at': createdAt.toUtc().toIso8601String(),
      'resolved_at': resolvedAt?.toUtc().toIso8601String(),
    };
  }

  factory EntityConflictRecord.fromMap(Map<String, dynamic> map) {
    return EntityConflictRecord(
      id: map['id'] as String,
      merchantId: map['merchant_id'] as String,
      entityId: map['entity_id'] as String,
      entityType: map['entity_type'] as String,
      conflictingField: map['conflicting_field'] as String,
      localVersion: (map['local_version'] as num).toInt(),
      serverVersion: (map['server_version'] as num).toInt(),
      deviceId: map['device_id'] as String,
      localPayload: Map<String, dynamic>.from(map['local_payload'] as Map),
      serverPayload: Map<String, dynamic>.from(map['server_payload'] as Map),
      resolutionStatus: (map['resolution_status'] as String?) ?? 'unresolved',
      resolutionDetails: (map['resolution_details'] as String?) ?? '',
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      resolvedAt: map['resolved_at'] != null
          ? DateTime.parse(map['resolved_at'] as String).toUtc()
          : null,
    );
  }
}

class RemoteApplyResult {
  const RemoteApplyResult({
    required this.appliedCount,
    required this.skippedCount,
    required this.errors,
  });

  final int appliedCount;
  final int skippedCount;
  final List<String> errors;

  bool get hasErrors => errors.isNotEmpty;
}

