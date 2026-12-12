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
}

