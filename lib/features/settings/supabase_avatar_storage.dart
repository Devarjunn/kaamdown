import 'dart:math';
import 'dart:typed_data';

import 'package:supabase/supabase.dart';

import 'profile_media.dart';

/// Owner-only private avatar storage backed by Supabase Storage `avatars` bucket
/// and `public.profile_avatars` pointer table (V2-06).
class SupabaseAvatarStorage implements AvatarStorage {
  SupabaseAvatarStorage(this._client, this._owner, this._active);

  final SupabaseClient _client;
  final String _owner;
  final bool Function() _active;

  static const bucket = 'avatars';
  static const table = 'profile_avatars';

  void _checkSession() {
    if (!_active() || _client.auth.currentUser?.id != _owner) {
      throw StateError('Signed out');
    }
  }

  String _extFor(String mime) => switch (mime) {
    'image/jpeg' => 'jpg',
    'image/png' => 'png',
    'image/webp' => 'webp',
    _ => throw const AvatarValidationException(
      'Choose a JPEG, PNG or WebP image.',
    ),
  };

  String _newPath(String mime) {
    final rng = Random.secure();
    final nonce = List.generate(
      12,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return '$_owner/$nonce.${_extFor(mime)}';
  }

  @override
  Future<String?> loadPath() async {
    _checkSession();
    final row = await _client
        .from(table)
        .select('object_path')
        .eq('user_id', _owner)
        .maybeSingle();
    _checkSession();
    return row?['object_path'] as String?;
  }

  @override
  Future<Uint8List?> download(String path) async {
    _checkSession();
    if (!path.startsWith('$_owner/')) {
      throw StateError('Unexpected avatar path');
    }
    final bytes = await _client.storage.from(bucket).download(path);
    _checkSession();
    return bytes;
  }

  @override
  Future<String> replace(
    Uint8List bytes,
    String mimeType, {
    String? previous,
  }) async {
    _checkSession();
    final checkedMime = validateAvatarBytes(bytes);
    final nextPath = _newPath(checkedMime);
    await _client.storage
        .from(bucket)
        .uploadBinary(
          nextPath,
          bytes,
          fileOptions: FileOptions(contentType: checkedMime, upsert: false),
        );
    try {
      _checkSession();
      // Update pointer only after upload succeeds. On failure clean up the orphan.
      await _client.from(table).upsert({
        'user_id': _owner,
        'object_path': nextPath,
        'mime_type': checkedMime,
      });
    } catch (_) {
      try {
        await _client.storage.from(bucket).remove([nextPath]);
      } catch (_) {
        // Leave cleanup to recovery if the connection dropped.
      }
      rethrow;
    }
    if (previous != null &&
        previous != nextPath &&
        previous.startsWith('$_owner/')) {
      try {
        await _client.storage.from(bucket).remove([previous]);
      } catch (_) {
        // Never fail the already-committed replacement on best-effort old file cleanup.
      }
    }
    return nextPath;
  }

  @override
  Future<void> remove(String path) async {
    _checkSession();
    if (!path.startsWith('$_owner/')) {
      throw StateError('Unexpected avatar path');
    }
    await _client.from(table).delete().eq('user_id', _owner);
    try {
      await _client.storage.from(bucket).remove([path]);
    } catch (_) {
      // Reference is already cleared; unreferenced object cleanup is best-effort.
    }
  }
}
