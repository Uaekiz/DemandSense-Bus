import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'api_exception.dart';

class ApiClient {
  final http.Client _client;
  final String _baseUrl;
  final Duration _timeout;

  ApiClient({
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
    this._timeout = ApiConfig.requestTimeout,
  }) : _client = client ?? http.Client(),
       _baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), '');

  Future<Map<String, dynamic>> get(String path, {String? accessToken}) {
    return _request(method: 'GET', path: path, accessToken: accessToken);
  }

  Future<Map<String, dynamic>> post(
    String path, {
    required Map<String, dynamic> body,
    String? accessToken,
  }) {
    return _request(
      method: 'POST',
      path: path,
      body: body,
      accessToken: accessToken,
    );
  }

  Uri _buildUri(String path) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';

    return Uri.parse('$_baseUrl$normalizedPath');
  }

  Map<String, String> _buildHeaders({String? accessToken}) {
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json; charset=utf-8',
      if (accessToken != null && accessToken.isNotEmpty)
        'Authorization': 'Bearer $accessToken',
    };
  }

  Future<Map<String, dynamic>> _request({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    String? accessToken,
  }) async {
    try {
      final request = http.Request(method, _buildUri(path))
        ..headers.addAll(_buildHeaders(accessToken: accessToken))
        ..followRedirects = false;

      if (body != null) {
        request.bodyBytes = utf8.encode(jsonEncode(body));
      }

      final response = await _send(request).timeout(_timeout);

      return _handleResponse(response);
    } on TimeoutException {
      throw const ApiException(
        code: 'REQUEST_TIMEOUT',
        message: 'The request timed out.',
      );
    } on http.ClientException {
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Unable to connect to the server.',
      );
    }
  }

  Future<http.Response> _send(http.Request request) async {
    final response = await _client.send(request);

    return http.Response.fromStream(response);
  }

  Map<String, dynamic>? _decodeBody(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));

      if (decoded is Map<String, dynamic>) {
        return decoded;
      }

      return null;
    } on FormatException {
      return null;
    }
  }

  Map<String, dynamic> _handleResponse(http.Response response) {
    final statusCode = response.statusCode;
    final decoded = _decodeBody(response);

    if (statusCode >= 200 && statusCode < 300) {
      if (decoded == null) {
        throw ApiException(
          code: 'INVALID_RESPONSE',
          message: 'The server returned an invalid JSON response.',
          statusCode: statusCode,
        );
      }

      return decoded;
    }

    final retryAfterSeconds = int.tryParse(
      response.headers['retry-after'] ?? '',
    );

    final error = decoded?['error'];

    if (error is Map && error['code'] is String) {
      throw ApiException.fromJson(
        decoded!,
        statusCode: statusCode,
        retryAfterSeconds: retryAfterSeconds,
      );
    }

    throw ApiException(
      code: _fallbackErrorCode(statusCode),
      message: 'The server returned an unsuccessful response.',
      statusCode: statusCode,
      retryAfterSeconds: retryAfterSeconds,
    );
  }

  String _fallbackErrorCode(int statusCode) {
    switch (statusCode) {
      case 400:
        return 'INVALID_EVENT';

      case 401:
        return 'TOKEN_INVALID';

      case 403:
        return 'FORBIDDEN';

      case 404:
        return 'NOT_FOUND';

      case 422:
        return 'VALIDATION_ERROR';

      case 429:
        return 'RATE_LIMITED';

      default:
        return 'UNKNOWN_ERROR';
    }
  }

  void close() {
    _client.close();
  }
}
