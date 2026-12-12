import 'package:flutter/material.dart';

import 'core/app_config.dart';
import 'core/app_theme.dart';
import 'data/local/local_store_factory.dart';
import 'data/remote/sync_api_client.dart';
import 'data/sync/sync_engine.dart';
import 'presentation/screens/home_shell.dart';
import 'presentation/state/merchant_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final localStore = createLocalStore();
  final apiClient = HttpSyncApiClient(
    baseUrl: AppConfig.apiBaseUrl,
    apiKey: AppConfig.apiKey,
  );
  final syncEngine = SyncEngine(
    localStore: localStore,
    apiClient: apiClient,
    merchantId: AppConfig.defaultMerchantId,
  );
  final controller = MerchantController(
    localStore: localStore,
    apiClient: apiClient,
    syncEngine: syncEngine,
  )..init();

  runApp(VyaPoraApp(controller: controller));
}

class VyaPoraApp extends StatelessWidget {
  const VyaPoraApp({super.key, required this.controller});

  final MerchantController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: VyaPoraTheme.light(),
      home: HomeShell(controller: controller),
    );
  }
}

