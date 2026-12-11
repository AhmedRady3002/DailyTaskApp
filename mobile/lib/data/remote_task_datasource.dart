import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import '../domain/task.dart';

class RemoteSyncException implements Exception {
  const RemoteSyncException({
    required this.message,
    this.statusCode,
  });

  final String message;
  final int? statusCode;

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

  Future<RemoteSyncResponse> pushAndPullSync({
    required String baseUrl,
    required String since,
    required List<TaskItem> changes,
  }) async {
    final normalizedBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$normalizedBase/api/tasks/sync');

    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'since': since,
              'changes': changes.map((t) => t.toJson()).toList(),
            }),
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException catch (err) {
      throw RemoteNetworkException('Sync request timed out: $err');
    } on http.ClientException catch (err) {
      throw RemoteNetworkException('Network error during sync: $err');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RemoteSyncException(
        statusCode: response.statusCode,
        message: 'Sync failed (${response.statusCode}): ${response.body}',
      );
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
