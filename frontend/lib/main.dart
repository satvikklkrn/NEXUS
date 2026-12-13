import 'package:flutter/material.dart';

import 'core/app_config.dart';
import 'core/app_strings.dart';
import 'core/app_theme.dart';
import 'data/local/local_store_factory.dart';
import 'data/local/vyapora_db_factory.dart';
import 'data/remote/sync_api_client.dart';
import 'data/sync/sync_engine.dart';
import 'presentation/screens/home_shell.dart';
import 'presentation/screens/onboarding_screen.dart';
import 'presentation/screens/splash_screen.dart';
import 'presentation/state/merchant_controller.dart';
import 'presentation/state/workspace_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final localStore = createLocalStore();
  final vyaporaDb = createVyaporaDatabase();
  final apiClient = HttpSyncApiClient(
    baseUrl: AppConfig.apiBaseUrl,
    apiKey: AppConfig.apiKey,
  );
  final syncEngine = SyncEngine(
    localStore: localStore,
    apiClient: apiClient,
    merchantId: AppConfig.defaultMerchantId,
  );
  final merchantController = MerchantController(
    localStore: localStore,
    apiClient: apiClient,
    syncEngine: syncEngine,
    enableAutoSync: false,
  )..init();

  final workspaceController = WorkspaceController(
    database: vyaporaDb,
    merchantController: merchantController,
  )..init();

  runApp(VyaPoraApp(workspace: workspaceController));
}

class VyaPoraApp extends StatefulWidget {
  const VyaPoraApp({super.key, required this.workspace});

  final WorkspaceController workspace;

  @override
  State<VyaPoraApp> createState() => _VyaPoraAppState();
}

class _VyaPoraAppState extends State<VyaPoraApp> {
  bool _splashDone = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.workspace,
      builder: (context, _) {
        final Widget rootScreen;
        if (!_splashDone) {
          rootScreen = SplashScreen(
            onFinished: () {
              if (mounted) setState(() => _splashDone = true);
            },
          );
        } else if (widget.workspace.showOnboarding) {
          rootScreen = OnboardingScreen(
            onComplete: widget.workspace.completeOnboarding,
          );
        } else {
          rootScreen = HomeShell(workspace: widget.workspace);
        }

        final isDark = widget.workspace.settings.isDarkMode;
        final strings = AppStrings(widget.workspace.settings.languageCode);
        return AppStringsScope(
          strings: strings,
          child: MaterialApp(
            title: strings.t('app_name'),
            debugShowCheckedModeBanner: false,
            theme: VyaPoraTheme.light(),
            darkTheme: VyaPoraTheme.dark(),
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            home: rootScreen,
          ),
        );
      },
    );
  }
}
