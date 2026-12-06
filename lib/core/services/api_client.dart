import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../constants/app_config.dart';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message, {this.details});

  final int statusCode;
  final String message;
  final Object? details;

  bool get isUnauthorized => statusCode == 401;
  bool get isConflict => statusCode == 409;
  bool get isNetworkError => statusCode == 0;

  @override
  String toString() => message;
}

typedef TokenProvider = Future<String?> Function();
typedef UnauthorizedCallback = FutureOr<void> Function();

class ApiClient {
  ApiClient({
    String? baseUrl,
    http.Client? httpClient,
    TokenProvider? tokenProvider,
    UnauthorizedCallback? onUnauthorized,
    this.timeout = const Duration(seconds: 15),
  })  : baseUrl = _normalizeBaseUrl(baseUrl ?? AppConfig.apiBaseUrl),
        _http = httpClient ?? http.Client(),
        _tokenProvider = tokenProvider,
        _onUnauthorized = onUnauthorized;

  final String baseUrl;
  final Duration timeout;
  final http.Client _http;
  final TokenProvider? _tokenProvider;
  final UnauthorizedCallback? _onUnauthorized;

  static String _normalizeBaseUrl(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;

  Future<List<dynamic>> getList(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    final raw = await _sendRaw(
      'GET',
      path,
      query: query,
      authenticated: authenticated,
    );
    if (raw is List) return raw;
    if (raw is Map && raw['data'] is List) return raw['data'] as List;
    return const [];
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) =>
      _send('GET', path, query: query, authenticated: authenticated);

  Future<Map<String, dynamic>> post(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) =>
      _send('POST', path, query: query, body: body, authenticated: authenticated);

  Future<Map<String, dynamic>> put(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) =>
      _send('PUT', path, query: query, body: body, authenticated: authenticated);

  Future<Map<String, dynamic>> delete(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) =>
      _send('DELETE', path, query: query, authenticated: authenticated);

  Future<Uint8List> downloadBytes(String absoluteUrl) async {
    try {
      final uri = Uri.parse(absoluteUrl);
      final response = await _http.get(uri).timeout(timeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }
      throw ApiException(
        response.statusCode,
        'Unable to download file (${response.statusCode}).',
      );
    } on TimeoutException {
      throw const ApiException(
        0,
        'Download timed out. Please check your connection and try again.',
      );
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException(
        0,
        'Unable to download file. Please check your connection and try again.',
      );
    }
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool authenticated = true,
  }) async {
    final raw = await _sendRaw(
      method,
      path,
      query: query,
      body: body,
      authenticated: authenticated,
    );
    if (raw is Map<String, dynamic>) {
      return raw;
    }
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return {'success': true, 'data': raw};
  }

  Future<dynamic> _sendRaw(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool authenticated = true,
  }) async {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    var uri = Uri.parse('$baseUrl$normalizedPath');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }

    final headers = <String, String>{'Accept': 'application/json'};
    if (body != null) {
      headers['Content-Type'] = 'application/json';
    }
    if (authenticated) {
      final token = await _tokenProvider?.call();
      if (token != null && token.trim().isNotEmpty) {
        headers['Authorization'] = 'Bearer ${token.trim()}';
      }
    }

    http.Response response;
    try {
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) {
        request.body = jsonEncode(body);
      }
      final streamed = await _http.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        0,
        'The server took too long to respond. Please check your connection and try again.',
      );
    } catch (_) {
      throw const ApiException(
        0,
        'Unable to reach the backend server. Please check your internet connection and ensure the backend is running.',
      );
    }

    dynamic rawDecoded;
    if (response.bodyBytes.isNotEmpty) {
      try {
        final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
        if (bodyText.trim().isNotEmpty) {
          rawDecoded = jsonDecode(bodyText);
        }
      } on FormatException {
        rawDecoded = null;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return rawDecoded;
    }

    if (response.statusCode == 401 && authenticated) {
      await _onUnauthorized?.call();
    }

    final decoded = rawDecoded is Map ? rawDecoded : null;
    final detail = decoded?['detail'];
    String msg = 'Request failed (${response.statusCode}).';
    if (detail is String && detail.trim().isNotEmpty) {
      msg = detail;
    } else if (detail is Map && detail['message'] is String) {
      msg = detail['message'] as String;
    } else if (detail is List) {
      final parts = detail
          .whereType<Map>()
          .map((m) => m['msg'])
          .whereType<String>()
          .toList();
      if (parts.isNotEmpty) msg = parts.join(' ');
    }
    throw ApiException(response.statusCode, msg, details: detail);
  }
}
