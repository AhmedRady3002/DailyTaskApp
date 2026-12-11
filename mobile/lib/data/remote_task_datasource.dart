import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import '../domain/task.dart';
import '../domain/task_repository.dart';

class RemoteSyncException implements Exception {
  const RemoteSyncException({
    required this.message,
    this.statusCode,
    this.code,
  });

  final String message;
  final int? statusCode;
  final String? code;

  bool get isAuthError => statusCode == 401 || statusCode == 403;

  @override
  String toString() => message;
}

class RemoteNetworkException implements Exception {
  const RemoteNetworkException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RemoteSyncResponse {
  const RemoteSyncResponse({
    required this.syncCursor,
    required this.appliedCount,
    required this.tasks,
  });

  final String syncCursor;
  final int appliedCount;
  final List<TaskItem> tasks;
}

class RemoteTaskDatasource {
  RemoteTaskDatasource({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  String _normalizeBase(String baseUrl) =>
      baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Future<http.Response> _postJson(
    Uri uri, {
    Map<String, dynamic>? body,
    String? authToken,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null && authToken.isNotEmpty)
        'Authorization': 'Bearer $authToken',
    };
    try {
      return await _client
          .post(
            uri,
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException catch (err) {
      throw RemoteNetworkException('Request timed out: $err');
    } on http.ClientException catch (err) {
      throw RemoteNetworkException('Network error: $err');
    }
  }

  RemoteSyncException _buildError(http.Response response) {
    String? code;
    var message = 'Request failed (${response.statusCode})';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        code = decoded['code'] as String?;
        final errMsg = decoded['error'] as String?;
        if (errMsg != null && errMsg.isNotEmpty) {
          message = errMsg;
        }
      }
    } on FormatException {
      if (response.body.isNotEmpty) {
        message = response.body;
      }
    }
    return RemoteSyncException(
      statusCode: response.statusCode,
      code: code,
      message: message,
    );
  }

  AuthSession _parseAuthResponse(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _buildError(response);
    }
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final token = decoded['token'] as String;
    final user = decoded['user'] as Map<String, dynamic>;
    return AuthSession(
      token: token,
      userId: user['id'] as String,
      username: user['username'] as String,
    );
  }

  Future<AuthSession> _authenticate(
    String path, {
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final uri = Uri.parse('${_normalizeBase(baseUrl)}$path');
    final response = await _postJson(
      uri,
      body: {'username': username, 'password': password},
    );
    return _parseAuthResponse(response);
  }

  Future<AuthSession> register({
    required String baseUrl,
    required String username,
    required String password,
  }) {
    return _authenticate(
      '/api/auth/register',
      baseUrl: baseUrl,
      username: username,
      password: password,
    );
  }

  Future<AuthSession> login({
    required String baseUrl,
    required String username,
    required String password,
  }) {
    return _authenticate(
      '/api/auth/login',
      baseUrl: baseUrl,
      username: username,
      password: password,
    );
  }

  Future<void> logout({
    required String baseUrl,
    required String authToken,
  }) async {
    final uri = Uri.parse('${_normalizeBase(baseUrl)}/api/auth/logout');
    final response = await _postJson(uri, authToken: authToken);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _buildError(response);
    }
  }

  Future<RemoteSyncResponse> pushAndPullSync({
    required String baseUrl,
    required String authToken,
    required String since,
    required List<TaskItem> changes,
  }) async {
    final uri = Uri.parse('${_normalizeBase(baseUrl)}/api/tasks/sync');
    final response = await _postJson(
      uri,
      authToken: authToken,
      body: {
        'since': since,
        'changes': changes.map((t) => t.toJson()).toList(),
      },
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _buildError(response);
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final rawTasks = (decoded['tasks'] as List<dynamic>? ?? const []);
    final cursor =
        (decoded['syncCursor'] ?? decoded['serverTime']) as String;
    return RemoteSyncResponse(
      syncCursor: cursor,
      appliedCount: (decoded['appliedCount'] as num?)?.toInt() ?? 0,
      tasks: rawTasks
          .map((item) => TaskItem.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}
