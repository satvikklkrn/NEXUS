class AppStrings {
  const AppStrings(this.code);

  final String code; // 'en' | 'kn' | 'hi'

  static const supportedLanguages = [
    ('en', 'English'),
    ('kn', 'ಕನ್ನಡ (Kannada)'),
    ('hi', 'हिन्दी (Hindi)'),
  ];

  String t(String key) {
    final map = switch (code) {
      'kn' => _kn,
      'hi' => _hi,
      _ => _en,
    };
    return map[key] ?? _en[key] ?? key;
  }

  static const Map<String, String> _en = {
    'ledger': 'Ledger',
    'collection': 'Collection',
    'account': 'Account',
    'multi_device': 'Multi Device',
    'profile': 'Profile',
    'help_support': 'Help & Support',
    'settings': 'Settings',
    'dashboard': 'Dashboard',
    'customers': 'Customer Ledger',
    'billing': 'Billing',
    'inventory': 'Inventory',
    'reports': 'Reports',
    'sync_center': 'Sync Center',
    'payments': 'Payments',
    'history': 'History',
    'customer_khata': 'Customer Khata',
    'supplier_khata': 'Supplier Khata',
    'download_backup': 'Download Backup',
    'sync_now': 'Sync Now',
    'save_changes': 'Save Changes',
    'cancel': 'Cancel',
    'add_customer': 'Add Customer',
    'add_supplier': 'Add Supplier',
    'record_payment': 'Record Payment',
    'language': 'Language',
    'theme': 'Theme',
    'light_theme': 'Light Theme',
    'dark_theme': 'Dark Theme',
    'change_mobile': 'Change Mobile Number',
  };

  static const Map<String, String> _kn = {
    'ledger': 'ಖಾತೆ ಪುಸ್ತಕ (Ledger)',
    'collection': 'ವಸೂಲಿ (Collection)',
    'account': 'ಖಾತೆ (Account)',
    'multi_device': 'ಬಹು ಸಾಧನ (Multi Device)',
    'profile': 'ಪ್ರೊಫೈಲ್ (Profile)',
    'help_support': 'ಸಹಾಯ (Help & Support)',
    'settings': 'ಸೆಟ್ಟಿಂಗ್‌ಗಳು (Settings)',
    'dashboard': 'ಡ್ಯಾಶ್‌ಬೋರ್ಡ್',
    'customers': 'ಗ್ರಾಹಕ ಖಾತೆ',
    'billing': 'ಬಿಲ್ಲಿಂಗ್',
    'inventory': 'ದಾಸ್ತಾನು',
    'reports': 'ವರದಿಗಳು',
    'sync_center': 'ಸಿಂಕ್ ಕೇಂದ್ರ',
    'payments': 'ಪಾವತಿಗಳು',
    'history': 'ಇತಿಹಾಸ',
    'customer_khata': 'ಗ್ರಾಹಕ ಖಾತಾ',
    'supplier_khata': 'ಪೂರೈಕೆದಾರ ಖಾತಾ',
    'download_backup': 'ಬ್ಯಾಕಪ್ ಡೌನ್‌ಲೋಡ್',
    'sync_now': 'ಈಗ ಸಿಂಕ್ ಮಾಡಿ',
    'save_changes': 'ಬದಲಾವಣೆಗಳನ್ನು ಉಳಿಸಿ',
    'cancel': 'ರದ್ದುಮಾಡಿ',
    'add_customer': 'ಗ್ರಾಹಕರನ್ನು ಸೇರಿಸಿ',
    'add_supplier': 'ಪೂರೈಕೆದಾರರನ್ನು ಸೇರಿಸಿ',
    'record_payment': 'ಪಾವತಿ ದಾಖಲಿಸಿ',
    'language': 'ಭಾಷೆ (Language)',
    'theme': 'ಥೀಮ್ (Theme)',
    'light_theme': 'ಲೈಟ್ ಥೀಮ್',
    'dark_theme': 'ಡಾರ್ಕ್ ಥೀಮ್',
    'change_mobile': 'ಮೊಬೈಲ್ ಸಂಖ್ಯೆ ಬದಲಾಯಿಸಿ',
  };

  static const Map<String, String> _hi = {
    'ledger': 'खाता बही (Ledger)',
    'collection': 'कलेक्शन (Collection)',
    'account': 'अकाउंट (Account)',
    'multi_device': 'मल्टी डिवाइस (Multi Device)',
    'profile': 'प्रोफ़ाइल (Profile)',
    'help_support': 'सहायता (Help & Support)',
    'settings': 'सेटिंग्स (Settings)',
    'dashboard': 'डैशबोर्ड',
    'customers': 'ग्राहक खाता',
    'billing': 'बिलिंग',
    'inventory': 'इन्वेंटरी',
    'reports': 'रिपोर्ट्स',
    'sync_center': 'सिंक केंद्र',
    'payments': 'भुगतान',
    'history': 'इतिहास',
    'customer_khata': 'ग्राहक खाता',
    'supplier_khata': 'सप्लायर खाता',
    'download_backup': 'बैकअप डाउनलोड',
    'sync_now': 'अभी सिंक करें',
    'save_changes': 'बदलाव सहेजें',
    'cancel': 'रद्द करें',
    'add_customer': 'ग्राहक जोड़ें',
    'add_supplier': 'सप्लायर जोड़ें',
    'record_payment': 'भुगतान दर्ज करें',
    'language': 'भाषा (Language)',
    'theme': 'थीम (Theme)',
    'light_theme': 'लाइट थीम',
    'dark_theme': 'डार्क थीम',
    'change_mobile': 'मोबाइल नंबर बदलें',
  };
}

