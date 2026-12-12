import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/merchant_transaction.dart';
import '../../domain/models/sync_models.dart';

class SyncPushResult {
  const SyncPushResult({
    required this.acceptedIds,
    required this.duplicateIds,
    required this.conflicts,
    required this.serverTime,
  });

  final List<String> acceptedIds;
  final List<String> duplicateIds;
  final List<SyncConflict> conflicts;
  final DateTime serverTime;
}

class SyncPullResult {
  const SyncPullResult({
    required this.transactions,
    required this.serverTime,
  });

  final List<MerchantTransaction> transactions;
  final DateTime serverTime;
}

class OperationAckResult {
  const OperationAckResult({
    required this.operationId,
    required this.entityId,
    required this.status,
    this.serverVersion,
    required this.serverAckAt,
    this.detail = '',
    this.conflictId,
  });

  final String operationId;
  final String entityId;
  final String status; // accepted | duplicate | rejected | conflict
  final int? serverVersion;
  final DateTime serverAckAt;
  final String detail;
  final String? conflictId;

  factory OperationAckResult.fromMap(Map<String, dynamic> map) {
    return OperationAckResult(
      operationId: map['operation_id'] as String,
      entityId: map['entity_id'] as String,
      status: map['status'] as String,
      serverVersion: (map['server_version'] as num?)?.toInt(),
      serverAckAt: DateTime.parse(map['server_ack_at'] as String).toUtc(),
      detail: (map['detail'] as String?) ?? '',
      conflictId: map['conflict_id'] as String?,
    );
  }
}

class RemoteChangesPayload {
  const RemoteChangesPayload({
    required this.customers,
    required this.products,
    required this.sales,
    required this.payments,
    required this.stockMovements,
    this.suppliers = const [],
    this.supplierTransactions = const [],
    this.teamMembers = const [],
    this.merchantSettings,
    required this.serverTime,
    this.nextCursor,
  });

  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> sales;
  final List<Map<String, dynamic>> payments;
  final List<Map<String, dynamic>> stockMovements;
  final List<Map<String, dynamic>> suppliers;
  final List<Map<String, dynamic>> supplierTransactions;
  final List<Map<String, dynamic>> teamMembers;
  final Map<String, dynamic>? merchantSettings;
  final DateTime serverTime;
  final String? nextCursor;
}

abstract class SyncApiClient {
  Future<bool> checkHealth();

  Future<SyncPushResult> pushTransactions({
    required String merchantId,
    required List<MerchantTransaction> transactions,
  });

  Future<SyncPullResult> pullTransactions({
    required String merchantId,
    DateTime? since,
  });

  Future<MerchantTransaction> resolveConflict({
    required String merchantId,
    required String clientTxId,
    required String strategy,
    MerchantTransaction? clientRecord,
  });

  // --- Phase 05 Outbox Sync Methods ---
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  });

  Future<RemoteChangesPayload> downloadChanges({
    required String merchantId,
    DateTime? cursor,
    int limit = 100,
  });

  Future<List<EntityConflictRecord>> fetchConflicts({
    required String merchantId,
  });

  Future<EntityConflictRecord> resolveEntityConflict({
    required String merchantId,
    required String conflictId,
    required String strategy,
  });
}

class HttpSyncApiClient implements SyncApiClient {
  HttpSyncApiClient({
    required this.baseUrl,
    this.apiKey = '',
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final String apiKey;
  final http.Client _client;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
      };

  Uri _uri(String path, [Map<String, String>? query]) {
    final normalized = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$normalized$path').replace(queryParameters: query);
  }

  @override
  Future<bool> checkHealth() async {
    try {
      final response = await _client
          .get(_uri('/health'), headers: _headers)
          .timeout(const Duration(seconds: 4));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<SyncPushResult> pushTransactions({
    required String merchantId,
    required List<MerchantTransaction> transactions,
  }) async {
    final response = await _client
        .post(
          _uri('/api/v1/sync/push'),
          headers: _headers,
          body: jsonEncode({
            'merchant_id': merchantId,
            'transactions': transactions.map((e) => e.toApiPayload()).toList(),
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw Exception('Sync push failed (${response.statusCode}): ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final rawConflicts = (data['conflicts'] as List<dynamic>? ?? []);
    return SyncPushResult(
      acceptedIds: List<String>.from(data['accepted_ids'] as List<dynamic>? ?? []),
      duplicateIds: List<String>.from(data['duplicate_ids'] as List<dynamic>? ?? []),
      conflicts: rawConflicts
          .map((c) => SyncConflict.fromMap(Map<String, dynamic>.from(c as Map)))
          .toList(),
      serverTime: DateTime.parse(data['server_time'] as String).toUtc(),
    );
  }

  @override
  Future<SyncPullResult> pullTransactions({
    required String merchantId,
    DateTime? since,
  }) async {
    final query = <String, String>{
      'merchant_id': merchantId,
      if (since != null) 'since': since.toUtc().toIso8601String(),
    };
    final response = await _client
        .get(_uri('/api/v1/sync/pull', query), headers: _headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw Exception('Sync pull failed (${response.statusCode}): ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final rawList = (data['transactions'] as List<dynamic>? ?? []);
    return SyncPullResult(
      transactions: rawList
          .map((e) => MerchantTransaction.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      serverTime: DateTime.parse(data['server_time'] as String).toUtc(),
    );
  }

  @override
  Future<MerchantTransaction> resolveConflict({
    required String merchantId,
    required String clientTxId,
    required String strategy,
    MerchantTransaction? clientRecord,
  }) async {
    final response = await _client
        .post(
          _uri('/api/v1/sync/resolve'),
          headers: _headers,
          body: jsonEncode({
            'merchant_id': merchantId,
            'client_tx_id': clientTxId,
            'strategy': strategy,
            if (clientRecord != null) 'client_record': clientRecord.toApiPayload(),
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw Exception('Resolve conflict failed (${response.statusCode}): ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return MerchantTransaction.fromMap(data);
  }

  @override
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  }) async {
    final response = await _client
        .post(
          _uri('/api/v1/sync/operations'),
          headers: {..._headers, 'X-Merchant-Id': merchantId},
          body: jsonEncode({
            'merchant_id': merchantId,
            'operations': operations.map((o) => o.toApiJson()).toList(),
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      throw Exception('Operation sync failed (${response.statusCode}): ${response.body}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final rawAcks = data['acknowledgements'] as List<dynamic>? ?? [];
    return rawAcks
        .map((a) => OperationAckResult.fromMap(Map<String, dynamic>.from(a as Map)))
        .toList();
  }

  @override
  Future<RemoteChangesPayload> downloadChanges({
    required String merchantId,
    DateTime? cursor,
    int limit = 100,
  }) async {
    final query = <String, String>{
      'merchant_id': merchantId,
      'limit': '$limit',
      if (cursor != null) 'cursor': cursor.toUtc().toIso8601String(),
    };
    final response = await _client
        .get(
          _uri('/api/v1/sync/changes', query),
          headers: {..._headers, 'X-Merchant-Id': merchantId},
        )
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      throw Exception('Download changes failed (${response.statusCode}): ${response.body}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    List<Map<String, dynamic>> mapList(String key) =>
        (data[key] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

    return RemoteChangesPayload(
      customers: mapList('customers'),
      products: mapList('products'),
      sales: mapList('sales'),
      payments: mapList('payments'),
      stockMovements: mapList('stock_movements'),
      suppliers: mapList('suppliers'),
      supplierTransactions: mapList('supplier_transactions'),
      teamMembers: mapList('team_members'),
      merchantSettings: data['merchant_settings'] is Map
          ? Map<String, dynamic>.from(data['merchant_settings'] as Map)
          : null,
      serverTime: DateTime.parse(data['server_time'] as String).toUtc(),
      nextCursor: data['next_cursor'] as String?,
    );
  }

  @override
  Future<List<EntityConflictRecord>> fetchConflicts({
    required String merchantId,
  }) async {
    final response = await _client
        .get(
          _uri('/api/v1/sync/conflicts', {'merchant_id': merchantId}),
          headers: {..._headers, 'X-Merchant-Id': merchantId},
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw Exception('Fetch conflicts failed (${response.statusCode}): ${response.body}');
    }
    final list = jsonDecode(response.body) as List<dynamic>;
    return list
        .map((e) => EntityConflictRecord.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<EntityConflictRecord> resolveEntityConflict({
    required String merchantId,
    required String conflictId,
    required String strategy,
  }) async {
    final response = await _client
        .post(
          _uri('/api/v1/sync/conflicts/resolve'),
          headers: {..._headers, 'X-Merchant-Id': merchantId},
          body: jsonEncode({
            'merchant_id': merchantId,
            'conflict_id': conflictId,
            'strategy': strategy,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw Exception('Resolve entity conflict failed (${response.statusCode}): ${response.body}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return EntityConflictRecord.fromMap(data);
  }
}

