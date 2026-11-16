import 'package:flutter/foundation.dart';
import 'api_client.dart';

/// Sends feedback / bug reports to POST /api/feedback.
class FeedbackService {
  FeedbackService._();

  /// Returns null on success, or an error message.
  static Future<String?> send({
    required String kind, // FEEDBACK or BUG
    int? rating,
    String subject = '',
    String message = '',
  }) async {
    try {
      ApiClient.decode(await ApiClient.post('/api/feedback', json: {
        'kind': kind,
        if (rating != null) 'rating': rating,
        'subject': subject,
        'message': message,
        'device': '${defaultTargetPlatform.name} app',
      }));
      return null;
    } on ApiException catch (e) {
      final m = RegExp(r'"message"\s*:\s*"([^"]+)"').firstMatch(e.message);
      return m?.group(1) ?? e.message;
    }
  }
}
