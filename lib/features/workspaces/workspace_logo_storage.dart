import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

import '../../app/theme/honey_pot.dart';
import '../settings/profile_media.dart';
import 'workspace_models.dart';

/// Private cross-member group logo storage backed by Supabase Storage bucket
/// `workspace-logos` and `public.workspaces` owner-only RPCs (V2.5-04).
class SupabaseWorkspaceLogoStorage {
  SupabaseWorkspaceLogoStorage(this._client, this._owner, this._active);

  final SupabaseClient _client;
  final String _owner;
  final bool Function() _active;

  static const bucket = 'workspace-logos';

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

  String _newPath(String workspaceId, String mime) {
    final rng = Random.secure();
    final nonce = List.generate(
      12,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return '$workspaceId/$nonce.${_extFor(mime)}';
  }

  Future<Uint8List?> download(String workspaceId, String path) async {
    _checkSession();
    if (!path.startsWith('$workspaceId/')) {
      throw StateError('Unexpected group logo path');
    }
    final bytes = await _client.storage.from(bucket).download(path);
    _checkSession();
    return bytes;
  }

  Future<Workspace> replace(
    String workspaceId,
    Uint8List bytes,
    String mimeType, {
    String? previousPath,
  }) async {
    _checkSession();
    final checkedMime = validateAvatarBytes(bytes);
    final nextPath = _newPath(workspaceId, checkedMime);
    await _client.storage
        .from(bucket)
        .uploadBinary(
          nextPath,
          bytes,
          fileOptions: FileOptions(contentType: checkedMime, upsert: false),
        );
    late final Workspace updated;
    try {
      _checkSession();
      final row = await _client.rpc<Map<String, dynamic>>(
        'set_workspace_logo',
        params: {
          'p_workspace_id': workspaceId,
          'p_logo_path': nextPath,
          'p_mime_type': checkedMime,
        },
      );
      updated = Workspace.fromRow(row);
    } catch (_) {
      try {
        await _client.storage.from(bucket).remove([nextPath]);
      } catch (_) {
        // Best-effort cleanup if DB RPC fails; non-active objects stay unreadable by members.
      }
      rethrow;
    }
    if (previousPath != null &&
        previousPath != nextPath &&
        previousPath.startsWith('$workspaceId/')) {
      try {
        await _client.storage.from(bucket).remove([previousPath]);
      } catch (_) {
        // Previous object already detached from workspace record.
      }
    }
    return updated;
  }

  Future<Workspace> remove(String workspaceId, {String? path}) async {
    _checkSession();
    final row = await _client.rpc<Map<String, dynamic>>(
      'clear_workspace_logo',
      params: {'p_workspace_id': workspaceId},
    );
    if (path != null && path.startsWith('$workspaceId/')) {
      try {
        await _client.storage.from(bucket).remove([path]);
      } catch (_) {
        // Best-effort cleanup after DB reference cleared.
      }
    }
    return Workspace.fromRow(row);
  }
}

/// Circular group identity badge showing verified logo bytes or warm initials fallback.
class WorkspaceLogoAvatar extends StatelessWidget {
  const WorkspaceLogoAvatar({
    required this.workspace,
    this.bytes,
    this.size = 44,
    super.key,
  });

  final Workspace workspace;
  final Uint8List? bytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isFamily = workspace.kind == WorkspaceKind.family;
    final bg = isFamily
        ? HoneyPot.honey.withValues(alpha: 0.42)
        : HoneyPot.softSurface(context);
    final raw = bytes;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bg,
        border: Border.fromBorderSide(HoneyPot.outlineSoft(context)),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: raw != null
          ? Image.memory(
              raw,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  _InitialsText(workspace: workspace, size: size),
            )
          : _InitialsText(workspace: workspace, size: size),
    );
  }
}

class _InitialsText extends StatelessWidget {
  const _InitialsText({required this.workspace, required this.size});
  final Workspace workspace;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    workspace.initials,
    style: HoneyPot.type(
      (size * 0.36).clamp(12, 24),
      800,
      color: HoneyPot.ink(context),
    ),
  );
}
