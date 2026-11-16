import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

class ApiException implements Exception {
  final int? statusCode;
  final String message;
  ApiException(this.message, {this.statusCode});
  @override
  String toString() => message;
}

/// Thin wrapper over package:http for Nehal's REST endpoints.
class ApiClient {
  ApiClient._();

  static String? token;
  static const _timeout = Duration(seconds: 10);

  static Uri uri(String path, [Map<String, dynamic>? query]) {
    final base = Uri.parse(AppConfig.httpBase);
    return base.replace(
      path: path,
      queryParameters: query?.map((k, v) => MapEntry(k, v.toString())),
    );
  }

  static Map<String, String> _headers({bool json = false}) => {
        if (json) 'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  static Future<http.Response> get(String path, [Map<String, dynamic>? query]) =>
      _wrap(http.get(uri(path, query), headers: _headers()));

  static Future<http.Response> post(String path,
          {Map<String, dynamic>? query, Object? json}) =>
      _wrap(http.post(uri(path, query),
          headers: _headers(json: json != null), body: json == null ? null : jsonEncode(json)));

  static Future<http.Response> put(String path, {Map<String, dynamic>? query, Object? json}) =>
      _wrap(http.put(uri(path, query),
          headers: _headers(json: json != null), body: json == null ? null : jsonEncode(json)));

  static Future<http.Response> delete(String path, [Map<String, dynamic>? query]) =>
      _wrap(http.delete(uri(path, query), headers: _headers()));

  static Future<http.Response> _wrap(Future<http.Response> f) async {
    try {
      return await f.timeout(_timeout);
    } on TimeoutException {
      throw ApiException('Server did not respond (${AppConfig.serverHost})');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('Cannot reach server at ${AppConfig.serverHost}');
    }
  }

  /// Decodes a JSON body or throws for non-2xx responses.
  static dynamic decode(http.Response r) {
    if (r.statusCode < 200 || r.statusCode >= 300) {
      final body = r.body.isNotEmpty ? r.body : 'HTTP ${r.statusCode}';
      throw ApiException(body, statusCode: r.statusCode);
    }
    if (r.body.isEmpty) return null;
    return jsonDecode(utf8.decode(r.bodyBytes));
  }
}
