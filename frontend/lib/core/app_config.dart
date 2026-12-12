import 'package:flutter/foundation.dart';

class AppConfig {
  static const String appName = 'Vya.pora';
  static const String tagline = 'Sync it, Trust it....';
  static const String defaultMerchantId = '11111111-1111-1111-1111-111111111111';

  static const String _envApiUrl = String.fromEnvironment('API_BASE_URL');
  static const String apiKey = String.fromEnvironment('VYA_PORA_API_KEY');

  static String get apiBaseUrl {
    if (_envApiUrl.isNotEmpty) return _envApiUrl;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }
}

