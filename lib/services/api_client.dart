import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import 'api_log.dart';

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
      _wrap('GET', path, () => http.get(uri(path, query), headers: _headers()));

  static Future<http.Response> post(String path,
          {Map<String, dynamic>? query, Object? json}) =>
      _wrap('POST', path, () => http.post(uri(path, query),
          headers: _headers(json: json != null), body: json == null ? null : jsonEncode(json)));

  static Future<http.Response> put(String path, {Map<String, dynamic>? query, Object? json}) =>
      _wrap('PUT', path, () => http.put(uri(path, query),
          headers: _headers(json: json != null), body: json == null ? null : jsonEncode(json)));

  static Future<http.Response> delete(String path, [Map<String, dynamic>? query]) =>
      _wrap('DELETE', path, () => http.delete(uri(path, query), headers: _headers()));

  /// Every call is recorded in [ApiLog] (API CHECK screen).
  static Future<http.Response> _wrap(
      String method, String path, Future<http.Response> Function() send) async {
    final watch = Stopwatch()..start();
    final label = '$method $path';
    try {
      final r = await send().timeout(_timeout);
      final ok = r.statusCode >= 200 && r.statusCode < 300;
      ApiLog.add(ApiLogEntry(
        kind: 'HTTP',
        label: label,
        status: r.statusCode,
        ms: watch.elapsedMilliseconds,
        ok: ok,
        detail: ok ? null : ApiLog.preview(r.body),
      ));
      return r;
    } on TimeoutException {
      ApiLog.add(ApiLogEntry(
          kind: 'HTTP', label: label, ms: watch.elapsedMilliseconds, ok: false,
          detail: 'No answer in ${_timeout.inSeconds}s from ${AppConfig.serverHost}'));
      throw ApiException('Server did not respond (${AppConfig.serverHost})');
    } catch (e) {
      ApiLog.add(ApiLogEntry(
          kind: 'HTTP', label: label, ms: watch.elapsedMilliseconds, ok: false,
          detail: 'Cannot reach ${AppConfig.serverHost}: $e'));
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
