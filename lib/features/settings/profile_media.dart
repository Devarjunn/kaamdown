import 'dart:async';

import 'package:flutter/services.dart';

const maxAvatarBytes = 5 * 1024 * 1024;

class AvatarValidationException implements Exception {
  const AvatarValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Validates size and file signature beyond filename extensions.
String validateAvatarBytes(Uint8List bytes) {
  if (bytes.isEmpty) {
    throw const AvatarValidationException('That image is empty.');
  }
  if (bytes.length > maxAvatarBytes) {
    throw const AvatarValidationException('Choose a photo up to 5 MB.');
  }
  // JPEG: FF D8 FF
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'image/jpeg';
  }
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return 'image/png';
  }
  // WebP: RIFF????WEBP
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  throw const AvatarValidationException('Choose a JPEG, PNG or WebP image.');
}

class PickedAvatar {
  const PickedAvatar({required this.bytes, required this.mimeType});
  final Uint8List bytes;
  final String mimeType;
}

abstract interface class AvatarPicker {
  Future<PickedAvatar?> pick();
}

class AndroidAvatarPicker implements AvatarPicker {
  const AndroidAvatarPicker();
  static const _channel = MethodChannel('kaamdown/photos');

  @override
  Future<PickedAvatar?> pick() async {
    final result = await _channel.invokeMapMethod<String, dynamic>('pick');
    if (result == null) return null;
    final bytes = result['bytes'];
    if (bytes is! Uint8List) {
      throw const AvatarValidationException('Could not read that photo.');
    }
    final mime = validateAvatarBytes(bytes);
    return PickedAvatar(bytes: bytes, mimeType: mime);
  }
}

/// Optional private cross-device avatar storage (V2-06).
abstract interface class AvatarStorage {
  Future<String?> loadPath();
  Future<Uint8List?> download(String path);
  Future<String> replace(Uint8List bytes, String mimeType, {String? previous});
  Future<void> remove(String path);
}
