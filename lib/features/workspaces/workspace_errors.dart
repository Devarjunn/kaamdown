import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' show ClientException;
import 'package:supabase/supabase.dart';

enum WorkspaceErrorKind {
  missingMigration,
  authRequired,
  permissionDenied,
  storageUnavailable,
  network,
  invalidResponse,
  unknown,
}

/// Optional interface allowing repositories to report degraded V2.5 schema
/// availability (e.g. pending hosted migration) without breaking existing mocks.
abstract interface class WorkspaceSchemaAware {
  bool get schemaUpdateNeeded;
}

class WorkspaceException implements Exception {
  const WorkspaceException({
    required this.kind,
    required this.message,
    this.code,
  });

  final WorkspaceErrorKind kind;
  final String message;
  final String? code;

  @override
  String toString() => message;
}

bool isMissingColumnError(
  Object error, {
  Iterable<String> columnHints = const [],
}) {
  if (error is! PostgrestException) return false;
  final code = error.code ?? '';
  if (code != '42703' && code != 'PGRST204') return false;
  if (columnHints.isEmpty) return true;
  final text = '${error.message} ${error.details ?? ''} ${error.hint ?? ''}'
      .toLowerCase();
  return columnHints.any((hint) => text.contains(hint.toLowerCase()));
}

bool isMissingRelationOrRpcError(Object error) {
  if (error is! PostgrestException) return false;
  final code = error.code ?? '';
  return code == '42P01' ||
      code == 'PGRST205' ||
      code == 'PGRST202' ||
      code == '42883';
}

WorkspaceException classifyWorkspaceError(
  Object error, {
  required String fallback,
}) {
  if (error is WorkspaceException) return error;

  if (error is StateError && error.message == 'Signed out') {
    return const WorkspaceException(
      kind: WorkspaceErrorKind.authRequired,
      message: 'Your session ended. Sign in again to view your groups.',
    );
  }

  if (error is AuthException) {
    return WorkspaceException(
      kind: WorkspaceErrorKind.authRequired,
      code: error.statusCode,
      message: 'Your session expired. Sign in again to view your groups.',
    );
  }

  if (error is StorageException) {
    final status = error.statusCode ?? '';
    final lower = error.message.toLowerCase();
    if (status == '404' || lower.contains('bucket not found')) {
      return WorkspaceException(
        kind: WorkspaceErrorKind.storageUnavailable,
        code: status.isEmpty ? null : status,
        message: 'Group logo storage is not available yet. Groups still work with initials.',
      );
    }
    if (status == '401' || status == '403' || lower.contains('unauthorized')) {
      return WorkspaceException(
        kind: WorkspaceErrorKind.permissionDenied,
        code: status.isEmpty ? null : status,
        message: 'You do not have permission to change this group logo.',
      );
    }
    return WorkspaceException(
      kind: WorkspaceErrorKind.storageUnavailable,
      code: status.isEmpty ? null : status,
      message: 'Could not reach group logo storage right now.',
    );
  }

  if (error is PostgrestException) {
    final code = error.code ?? '';
    if (isMissingColumnError(error) || isMissingRelationOrRpcError(error)) {
      return WorkspaceException(
        kind: WorkspaceErrorKind.missingMigration,
        code: code,
        message:
            'A pending database update is needed for this V2.5 group feature.',
      );
    }
    if (code == 'PGRST301' || code == 'PGRST302' || code == '401') {
      return WorkspaceException(
        kind: WorkspaceErrorKind.authRequired,
        code: code,
        message: 'Your session expired. Sign in again and retry.',
      );
    }
    if (code == '42501' || code == '403') {
      return WorkspaceException(
        kind: WorkspaceErrorKind.permissionDenied,
        code: code,
        message: 'You no longer have access to this group or action.',
      );
    }
    return WorkspaceException(
      kind: WorkspaceErrorKind.unknown,
      code: code.isEmpty ? null : code,
      message: fallback,
    );
  }

  if (error is SocketException ||
      error is ClientException ||
      error is TimeoutException) {
    return const WorkspaceException(
      kind: WorkspaceErrorKind.network,
      message:
          'Could not reach the server. Check your connection and try again.',
    );
  }

  if (error is FormatException || error is TypeError) {
    return WorkspaceException(
      kind: WorkspaceErrorKind.invalidResponse,
      message: 'Received an unexpected response for this group. Refresh and try again.',
    );
  }

  return WorkspaceException(
    kind: WorkspaceErrorKind.unknown,
    message: fallback,
  );
}
