import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

enum LanguagePackStatus {
  installed('Available offline'),
  available('Available to download'),
  downloading('Downloading…'),
  scheduled('Queued by Android'),
  failed('Download failed'),
  onlineOnly('Online only (offline unavailable)'),
  unsupported('Not supported on this device'),
  unknown('Check in device settings');

  const LanguagePackStatus(this.label);
  final String label;
}

class SpokenLanguage {
  const SpokenLanguage({
    required this.locale,
    required this.nativeName,
    required this.englishName,
    this.shortLabel,
  });

  final String locale;
  final String nativeName;
  final String englishName;
  final String? shortLabel;

  String get displayShort => shortLabel ?? englishName;
  String get fullLabel =>
      nativeName == englishName ? englishName : '$nativeName · $englishName';
}

/// Priority locales tested for Kaamdown V3 multilingual offline speech.
/// Additional device-reported offline locales are merged dynamically.
const List<SpokenLanguage> prioritySpokenLanguages = [
  SpokenLanguage(
    locale: 'en-IN',
    nativeName: 'English (India)',
    englishName: 'English (India)',
    shortLabel: 'English (IN)',
  ),
  SpokenLanguage(
    locale: 'en-US',
    nativeName: 'English (United States)',
    englishName: 'English (United States)',
    shortLabel: 'English (US)',
  ),
  SpokenLanguage(
    locale: 'en-GB',
    nativeName: 'English (United Kingdom)',
    englishName: 'English (United Kingdom)',
    shortLabel: 'English (UK)',
  ),
  SpokenLanguage(
    locale: 'hi-IN',
    nativeName: 'हिन्दी',
    englishName: 'Hindi',
    shortLabel: 'Hindi (IN)',
  ),
  SpokenLanguage(
    locale: 'bn-IN',
    nativeName: 'বাংলা (ভারত)',
    englishName: 'Bengali (India)',
    shortLabel: 'Bengali (IN)',
  ),
  SpokenLanguage(
    locale: 'bn-BD',
    nativeName: 'বাংলা (বাংলাদেশ)',
    englishName: 'Bengali (Bangladesh)',
    shortLabel: 'Bengali (BD)',
  ),
  SpokenLanguage(
    locale: 'ta-IN',
    nativeName: 'தமிழ்',
    englishName: 'Tamil',
    shortLabel: 'Tamil (IN)',
  ),
  SpokenLanguage(
    locale: 'ur-IN',
    nativeName: 'اردو (بھارت)',
    englishName: 'Urdu (India)',
    shortLabel: 'Urdu (IN)',
  ),
  SpokenLanguage(
    locale: 'ur-PK',
    nativeName: 'اردو (پاکستان)',
    englishName: 'Urdu (Pakistan)',
    shortLabel: 'Urdu (PK)',
  ),
  SpokenLanguage(
    locale: 'mr-IN',
    nativeName: 'मराठी',
    englishName: 'Marathi',
    shortLabel: 'Marathi (IN)',
  ),
  SpokenLanguage(
    locale: 'te-IN',
    nativeName: 'తెలుగు',
    englishName: 'Telugu',
    shortLabel: 'Telugu (IN)',
  ),
  SpokenLanguage(
    locale: 'gu-IN',
    nativeName: 'ગુજરાતી',
    englishName: 'Gujarati',
    shortLabel: 'Gujarati (IN)',
  ),
  SpokenLanguage(
    locale: 'kn-IN',
    nativeName: 'ಕನ್ನಡ',
    englishName: 'Kannada',
    shortLabel: 'Kannada (IN)',
  ),
  SpokenLanguage(
    locale: 'ml-IN',
    nativeName: 'മലയാളം',
    englishName: 'Malayalam',
    shortLabel: 'Malayalam (IN)',
  ),
  SpokenLanguage(
    locale: 'pa-IN',
    nativeName: 'ਪੰਜਾਬੀ',
    englishName: 'Punjabi',
    shortLabel: 'Punjabi (IN)',
  ),
];

SpokenLanguage spokenLanguageFor(String locale) {
  final normalized = locale.replaceAll('_', '-').toLowerCase();
  for (final item in prioritySpokenLanguages) {
    if (item.locale.toLowerCase() == normalized) return item;
  }
  return SpokenLanguage(
    locale: locale,
    nativeName: locale,
    englishName: locale,
    shortLabel: locale,
  );
}

class LanguagePackEntry {
  const LanguagePackEntry({
    required this.language,
    required this.status,
    this.progress,
    this.errorDetail,
  });

  final SpokenLanguage language;
  final LanguagePackStatus status;

  /// Real 0..100 progress reported by Android 14+ ModelDownloadListener, or null.
  final int? progress;
  final String? errorDetail;

  LanguagePackEntry copyWith({
    LanguagePackStatus? status,
    int? progress,
    bool clearProgress = false,
    String? errorDetail,
  }) => LanguagePackEntry(
    language: language,
    status: status ?? this.status,
    progress: clearProgress ? null : (progress ?? this.progress),
    errorDetail: errorDetail,
  );
}

/// Manages real device-reported offline speech language pack statuses & downloads.
class SpeechPackController extends ChangeNotifier {
  SpeechPackController({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('kaamdown/device_speech');

  final MethodChannel _channel;
  bool _checking = false;
  bool _disposed = false;
  bool _onDeviceAvailable = true;
  bool _enumerationSupported = false;
  int _apiLevel = 0;
  String? _note;

  List<LanguagePackEntry> _entries = [
    for (final lang in prioritySpokenLanguages)
      LanguagePackEntry(language: lang, status: LanguagePackStatus.unknown),
  ];

  bool get checking => _checking;
  bool get onDeviceAvailable => _onDeviceAvailable;
  bool get enumerationSupported => _enumerationSupported;
  int get apiLevel => _apiLevel;
  String? get note => _note;
  List<LanguagePackEntry> get entries => _entries;

  LanguagePackEntry entryFor(String locale) {
    final norm = locale.replaceAll('_', '-').toLowerCase();
    for (final entry in _entries) {
      if (entry.language.locale.toLowerCase() == norm) return entry;
    }
    return LanguagePackEntry(
      language: spokenLanguageFor(locale),
      status: LanguagePackStatus.unknown,
    );
  }

  /// Handles Android 14+ download events emitted by [DeviceSpeech].
  void handleEvent(MethodCall call) {
    if (_disposed) return;
    final args = call.arguments;
    if (args is! Map) return;
    final locale = (args['locale'] as String?) ?? '';
    if (locale.isEmpty) return;
    final norm = locale.replaceAll('_', '-').toLowerCase();
    switch (call.method) {
      case 'downloadProgress':
        final percent = (args['percent'] as num?)?.toInt();
        _patch(
          norm,
          (e) => e.copyWith(
            status: LanguagePackStatus.downloading,
            progress: percent?.clamp(0, 100),
          ),
        );
      case 'downloadSuccess':
        _patch(
          norm,
          (e) => e.copyWith(
            status: LanguagePackStatus.installed,
            clearProgress: true,
          ),
        );
        unawaited(refresh(locale: locale));
      case 'downloadScheduled':
        _patch(
          norm,
          (e) => e.copyWith(
            status: LanguagePackStatus.scheduled,
            clearProgress: true,
          ),
        );
      case 'downloadError':
        final code = args['error'];
        _patch(
          norm,
          (e) => e.copyWith(
            status: LanguagePackStatus.failed,
            clearProgress: true,
            errorDetail: code == null ? null : 'Code $code',
          ),
        );
    }
  }

  void _patch(
    String normalizedLocale,
    LanguagePackEntry Function(LanguagePackEntry) update,
  ) {
    var changed = false;
    _entries = [
      for (final entry in _entries)
        if (entry.language.locale.replaceAll('_', '-').toLowerCase() ==
            normalizedLocale)
          () {
            changed = true;
            return update(entry);
          }()
        else
          entry,
    ];
    if (changed && !_disposed) notifyListeners();
  }

  Future<void> refresh({String? locale}) async {
    if (_disposed || _checking) return;
    _checking = true;
    notifyListeners();
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'checkSupport',
        locale == null ? null : {'locale': locale},
      );
      if (_disposed) return;
      if (raw == null) {
        _enumerationSupported = false;
        _note = 'Could not check device speech support.';
        return;
      }
      _apiLevel = (raw['apiLevel'] as num?)?.toInt() ?? 0;
      _onDeviceAvailable = raw['onDeviceAvailable'] == true;
      _enumerationSupported = raw['supported'] == true;

      if (!_onDeviceAvailable) {
        _note = _apiLevel > 0 && _apiLevel < 31
            ? 'Offline on-device speech requires Android 12 or newer. You can still type tasks anytime.'
            : 'On-device speech recognition is unavailable on this phone. You can still type tasks anytime.';
        _entries = [
          for (final lang in prioritySpokenLanguages)
            LanguagePackEntry(
              language: lang,
              status: LanguagePackStatus.unsupported,
            ),
        ];
        return;
      }

      if (!_enumerationSupported) {
        _note = 'This Android version does not report installed speech packs. Open device speech settings to check or download packs.';
        _entries = [
          for (final lang in prioritySpokenLanguages)
            LanguagePackEntry(
              language: lang,
              status: LanguagePackStatus.unknown,
            ),
        ];
        return;
      }

      final installed = _normSet(raw['installed']);
      final available = _normSet(raw['available']);
      final pending = _normSet(raw['pending']);
      final onlineOnly = _normSet(raw['onlineOnly']);

      final byLocale = <String, SpokenLanguage>{
        for (final lang in prioritySpokenLanguages)
          lang.locale.toLowerCase(): lang,
      };
      for (final tag in {
        ...installed,
        ...available,
        ...pending,
        ...onlineOnly,
      }) {
        byLocale.putIfAbsent(tag, () => spokenLanguageFor(tag));
      }

      _note = null;
      _entries = [
        for (final entry in byLocale.entries)
          LanguagePackEntry(
            language: entry.value,
            status: installed.contains(entry.key)
                ? LanguagePackStatus.installed
                : pending.contains(entry.key)
                ? LanguagePackStatus.scheduled
                : available.contains(entry.key)
                ? LanguagePackStatus.available
                : onlineOnly.contains(entry.key)
                ? LanguagePackStatus.onlineOnly
                : LanguagePackStatus.unsupported,
          ),
      ];
    } on MissingPluginException {
      _enumerationSupported = false;
      _note = 'Speech support checks are available on Android devices.';
    } on PlatformException {
      _enumerationSupported = false;
      _note = 'Could not check language packs right now.';
    } finally {
      _checking = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> download(String locale) async {
    final norm = locale.replaceAll('_', '-').toLowerCase();
    _patch(
      norm,
      (e) => e.copyWith(
        status: LanguagePackStatus.downloading,
        clearProgress: true,
      ),
    );
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'downloadModel',
        {'locale': locale},
      );
      if (_disposed) return false;
      final status = res?['status'] as String?;
      if (status == 'installed') {
        _patch(
          norm,
          (e) => e.copyWith(
            status: LanguagePackStatus.installed,
            clearProgress: true,
          ),
        );
        return true;
      }
      _patch(
        norm,
        (e) => e.copyWith(
          status: LanguagePackStatus.scheduled,
          clearProgress: true,
        ),
      );
      return true;
    } on PlatformException catch (e) {
      if (_disposed) return false;
      _patch(
        norm,
        (entry) => entry.copyWith(
          status: e.code == 'unsupported'
              ? LanguagePackStatus.unknown
              : LanguagePackStatus.failed,
          clearProgress: true,
          errorDetail: e.message,
        ),
      );
      return false;
    } on MissingPluginException {
      if (_disposed) return false;
      _patch(
        norm,
        (entry) => entry.copyWith(
          status: LanguagePackStatus.unknown,
          clearProgress: true,
        ),
      );
      return false;
    }
  }

  Future<void> openSystemSettings() async {
    try {
      await _channel.invokeMethod<void>('openSpeechSettings');
    } catch (_) {
      // Safe no-op on non-Android hosts.
    }
  }

  Set<String> _normSet(dynamic raw) {
    if (raw is! List) return const {};
    return {
      for (final item in raw)
        if (item is String && item.trim().isNotEmpty)
          item.trim().replaceAll('_', '-').toLowerCase(),
    };
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
