import 'package:intl/intl.dart';

import '../models/phase2_models.dart';

enum ReminderLanguage {
  english('English'),
  hindi('हिन्दी (Hindi)'),
  kannada('ಕನ್ನಡ (Kannada)');

  const ReminderLanguage(this.label);
  final String label;
}

class ReminderService {
  const ReminderService();

  String generateDraft({
    required Customer customer,
    required ReminderLanguage language,
    String? merchantName,
    String? upiId,
    String? transactionSummary,
  }) {
    final amountStr =
        NumberFormat.decimalPattern('en_IN').format(customer.outstandingBalance);
    final store = (merchantName != null && merchantName.trim().isNotEmpty)
        ? merchantName.trim()
        : null;
    final upiLine = (upiId != null && upiId.trim().isNotEmpty)
        ? '\nUPI ID: ${upiId.trim()}'
        : '';
    final summaryLine =
        (transactionSummary != null && transactionSummary.trim().isNotEmpty)
            ? '\nSummary: ${transactionSummary.trim()}'
            : '';

    switch (language) {
      case ReminderLanguage.english:
        final fromLine = store != null ? '\n\nRegards,\n$store' : '';
        return 'Hello ${customer.name},\n\n'
            'This is a friendly reminder regarding your pending balance of ₹$amountStr in our account.$summaryLine$upiLine\n\n'
            'Please make the payment when convenient.\n\n'
            'Thank you for your support!$fromLine';

      case ReminderLanguage.hindi:
        final fromLine = store != null ? '\n\nसादर,\n$store' : '';
        return 'नमस्ते ${customer.name} जी,\n\n'
            'हमारे खाते में आपकी बकाया राशि ₹$amountStr के संबंध में यह एक विनम्र अनुस्मारक है।$summaryLine$upiLine\n\n'
            'कृपया अपनी सुविधानुसार भुगतान करने की कृपा करें।\n\n'
            'आपके सहयोग के लिए धन्यवाद!$fromLine';

      case ReminderLanguage.kannada:
        final fromLine = store != null ? '\n\nವಂದನೆಗಳು,\n$store' : '';
        return 'ನಮಸ್ಕಾರ ${customer.name},\n\n'
            'ನಮ್ಮ ಖಾತೆಯಲ್ಲಿ ನಿಮ್ಮ ಬಾಕಿ ಮೊತ್ತ ₹$amountStr ಕುರಿತು ಇದು ಸೌಹಾರ್ದಯುತ ನೆನಪಿಸುವಿಕೆಯಾಗಿದೆ.$summaryLine$upiLine\n\n'
            'ದಯವಿಟ್ಟು ನಿಮ್ಮ ಅನುಕೂಲಕ್ಕೆ ತಕ್ಕಂತೆ ಪಾವತಿ ಮಾಡಿ.\n\n'
            'ನಿಮ್ಮ ಸಹಕಾರಕ್ಕೆ ಧನ್ಯವಾದಗಳು!$fromLine';
    }
  }
}

