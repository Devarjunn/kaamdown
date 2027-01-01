import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test-only mock stream handler for EventChannels such as `kaamdown/shake`.
class _NoopStreamHandler extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {}

  @override
  void onCancel(Object? arguments) {}
}

/// Registers clean mocks for optional native EventChannels so widget/preview
/// tests do not log MissingPluginException during route creation or disposal.
void installOptionalChannelMocks() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in const ['kaamdown/shake', 'kaamdown/network']) {
    messenger.setMockStreamHandler(EventChannel(name), _NoopStreamHandler());
  }
}

void clearOptionalChannelMocks() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in const ['kaamdown/shake', 'kaamdown/network']) {
    messenger.setMockStreamHandler(EventChannel(name), null);
  }
}

/// Loads all bundled Kaamdown fonts plus the MaterialIcons font from the local
/// Flutter SDK cache when available so screenshot previews show real icons.
Future<void> loadTestFonts() async {
  for (final (family, file) in const [
    ('Nunito Sans', 'nunito-sans'),
    ('Noto Devanagari', 'noto-sans-devanagari'),
    ('Noto Bengali', 'noto-sans-bengali'),
    ('Noto Tamil', 'noto-sans-tamil'),
    ('Noto Arabic', 'noto-sans-arabic'),
  ]) {
    await (FontLoader(
      family,
    )..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
  }
  final candidates = <String>[];
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && root.isNotEmpty) {
    candidates.add(
      '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    );
    candidates.add(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  }
  final resolved = Platform.resolvedExecutable;
  if (resolved.contains('dart-sdk')) {
    final flutterBin = File(resolved).parent.parent.parent.parent.path;
    candidates.add(
      '$flutterBin/cache/artifacts/material_fonts/materialicons-regular.otf',
    );
    candidates.add(
      '$flutterBin/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    );
  }
  for (final path in candidates) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      break;
    }
  }
}
