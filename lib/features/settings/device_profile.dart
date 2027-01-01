import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/feature_flags.dart';
import '../tasks/personal_tasks.dart';
import 'profile_media.dart';

int minuteOfDay(TimeOfDay time) => time.hour * 60 + time.minute;
TimeOfDay clockTime(int minute) =>
    TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

bool inQuietHours(int minute, int start, int end) => start <= end
    ? minute >= start && minute < end
    : minute >= start || minute < end;

/// Computes the exact local delivery time when quiet hours defer [at].
DateTime afterQuietHours(DateTime at, int start, int end) {
  if (start == end) return at;
  final minute = minuteOfDay(TimeOfDay.fromDateTime(at));
  if (!inQuietHours(minute, start, end)) return at;
  final local = at.toLocal();
  final target = DateTime(
    local.year,
    local.month,
    local.day + (minute >= end ? 1 : 0),
    end ~/ 60,
    end % 60,
  );
  return target;
}

enum ReminderAlertType {
  notification('Notification', 'Standard reminder notification'),
  alarm('Alarm', 'Rings until dismissed or timed out');

  const ReminderAlertType(this.label, this.description);
  final String label, description;

  static ReminderAlertType parse(String? raw) =>
      raw == 'alarm' ? alarm : notification;
}

class AlarmSoundOption {
  const AlarmSoundOption({required this.uri, required this.title});
  final String uri, title;
}

class ReminderConfig {
  const ReminderConfig({
    required this.at,
    this.mode = ReminderAlertType.notification,
    this.soundUri = '',
    this.soundLabel = 'Device default',
    this.vibrate = true,
    this.snoozeMinutes = 5,
  });

  final DateTime at;
  final ReminderAlertType mode;
  final String soundUri;
  final String soundLabel;
  final bool vibrate;
  final int snoozeMinutes;

  ReminderConfig copyWith({
    DateTime? at,
    ReminderAlertType? mode,
    String? soundUri,
    String? soundLabel,
    bool? vibrate,
    int? snoozeMinutes,
  }) => ReminderConfig(
    at: at ?? this.at,
    mode: mode ?? this.mode,
    soundUri: soundUri ?? this.soundUri,
    soundLabel: soundLabel ?? this.soundLabel,
    vibrate: vibrate ?? this.vibrate,
    snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
  );

  Map<String, dynamic> toEntryJson(PersonalTask task, bool discreet) => {
    'at': at.millisecondsSinceEpoch,
    'due': task.draft.instant!.millisecondsSinceEpoch,
    'done': task.done,
    'mode': mode.name,
    'soundUri': soundUri,
    'soundLabel': soundLabel,
    'vibrate': vibrate,
    'snoozeMinutes': snoozeMinutes,
    if (!discreet && !task.done) 'title': task.title,
  };

  factory ReminderConfig.fromJson(Map<String, dynamic> row) => ReminderConfig(
    at: DateTime.fromMillisecondsSinceEpoch(row['at'] as int),
    mode: ReminderAlertType.parse(row['mode'] as String?),
    soundUri: (row['soundUri'] as String?) ?? '',
    soundLabel: ((row['soundLabel'] as String?)?.trim().isNotEmpty == true)
        ? row['soundLabel'] as String
        : 'Device default',
    vibrate: row['vibrate'] != false,
    snoozeMinutes: switch (row['snoozeMinutes']) {
      10 => 10,
      15 => 15,
      _ => 5,
    },
  );
}

/// Reminder clocks belong to the task's local date. Reject skipped local times.
DateTime? onTaskDay(String day, TimeOfDay time) {
  final date = DateTime.parse(day);
  final value = DateTime(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  );
  return calendarDay(value) == day && TimeOfDay.fromDateTime(value) == time
      ? value
      : null;
}

/// Device-only choices. This controller never writes to the task repository.
class DeviceProfile extends ChangeNotifier {
  DeviceProfile(
    this.owner, {
    this.email,
    this.name,
    this.avatarPicker,
    this.avatarStorage,
  });
  final String? email, name;
  final AvatarPicker? avatarPicker;
  final AvatarStorage? avatarStorage;
  bool dark = false, followDevice = true;
  ThemeMode get themeMode => followDevice
      ? ThemeMode.system
      : dark
      ? ThemeMode.dark
      : ThemeMode.light;
  final String owner;
  static const _channel = MethodChannel('kaamdown/reminders');

  // Session-only profile overrides (display name is never persisted remotely).
  String? _sessionName;
  Uint8List? _photoBytes;
  String? _photoMime;
  String? _remotePhotoPath;
  bool _photoRemoved = false;
  int _generation = 0;

  int get generation => _generation;
  String? get displayName => _sessionName ?? name;
  Uint8List? get photoBytes => _photoBytes;
  String? get photoMime => _photoMime;
  String? get remotePhotoPath => _remotePhotoPath;
  bool get hasRemoteStorage => avatarStorage != null;
  bool get hasPhoto => _photoBytes != null;

  /// Saves display name and photo preview in memory for this session only.
  void saveSessionProfile({
    required String displayName,
    Uint8List? photoBytes,
    String? photoMime,
    bool photoCleared = false,
  }) {
    if (_closed) return;
    _sessionName = displayName.trim();
    _photoBytes = photoBytes;
    _photoMime = photoBytes == null ? null : photoMime;
    _photoRemoved = photoCleared && photoBytes == null;
    notifyListeners();
  }

  /// Loads a saved private photo from V2-06 storage when available.
  Future<void> loadRemoteAvatar() async {
    final storage = avatarStorage;
    if (storage == null || _closed) return;
    final gen = _generation;
    try {
      final path = await storage.loadPath();
      if (_closed || gen != _generation || path == null || path.isEmpty) return;
      final bytes = await storage.download(path);
      if (_closed || gen != _generation || bytes == null) return;
      final mime = validateAvatarBytes(bytes);
      _remotePhotoPath = path;
      _photoBytes = bytes;
      _photoMime = mime;
      _photoRemoved = false;
      notifyListeners();
    } catch (_) {
      // Offline or broken images fall back gracefully without deleting remote files.
    }
  }

  /// Replaces the private remote photo (V2-06) safely without deleting on failure.
  Future<void> saveRemoteAvatar(Uint8List bytes, String mimeType) async {
    final storage = avatarStorage;
    if (storage == null || _closed) return;
    final gen = _generation;
    final previous = _remotePhotoPath;
    final nextPath = await storage.replace(bytes, mimeType, previous: previous);
    if (_closed || gen != _generation) return;
    _remotePhotoPath = nextPath;
    _photoBytes = bytes;
    _photoMime = mimeType;
    _photoRemoved = false;
    notifyListeners();
  }

  /// Removes the private remote photo (V2-06) after confirmation.
  Future<void> removeRemoteAvatar() async {
    final storage = avatarStorage;
    final previous = _remotePhotoPath;
    if (storage != null && previous != null && !_closed) {
      await storage.remove(previous);
    }
    if (_closed) return;
    _remotePhotoPath = null;
    _photoBytes = null;
    _photoMime = null;
    _photoRemoved = true;
    notifyListeners();
  }

  bool get photoRemoved => _photoRemoved;

  void _clearSessionMedia() {
    _generation++;
    _sessionName = null;
    _photoBytes = null;
    _photoMime = null;
    _remotePhotoPath = null;
    _photoRemoved = false;
    _sharedReminders = const [];
    _choices.removeWhere((id, _) => id.startsWith('ws:'));
    _originalDue.removeWhere((id, _) => id.startsWith('ws:'));
  }

  String language = 'English';
  String spokenLocale = 'en-IN';
  bool speakReplies = false;
  bool aiContextConsent = false;
  bool aiSummaryConsent = false;
  bool aiFallbackConsent = false;
  bool eveningCheckIn = false;
  int start = 22 * 60, end = 22 * 60;
  int _lastQuietStart = 22 * 60, _lastQuietEnd = 7 * 60;
  bool get quietHoursEnabled => start != end;
  void setQuietHoursEnabled(bool on) {
    if (on) {
      if (start == end) {
        start = _lastQuietStart == _lastQuietEnd ? 22 * 60 : _lastQuietStart;
        end = _lastQuietStart == _lastQuietEnd ? 7 * 60 : _lastQuietEnd;
      }
    } else {
      if (start != end) {
        _lastQuietStart = start;
        _lastQuietEnd = end;
      }
      end = start;
    }
  }

  bool enabled = true, discreet = false, reduced = false, large = false;
  bool allowed = false,
      exactAllowed = true,
      fullScreenAllowed = true,
      alarmChannelAllowed = true,
      ready = false;
  String? warning;
  bool _closed = false;
  int _revision = 0;
  List<PersonalTask>? _tasks;
  List<PersonalTask> _sharedReminders = const [];
  final _choices = <String, int>{};
  final _configs = <String, ReminderConfig>{};
  final _originalDue = <String, int>{};
  DateTime? reminderFor(String? id) {
    final at = _choices[id];
    return at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
  }

  ReminderConfig? configFor(String? id) {
    if (id == null) return null;
    if (_configs.containsKey(id)) return _configs[id];
    final at = reminderFor(id);
    return at == null ? null : ReminderConfig(at: at);
  }

  Future<void> open() async {
    if (_closed) return;
    try {
      final raw = await _channel.invokeMethod<String>('open', {'owner': owner});
      if (_closed) return;
      final data = jsonDecode(raw!) as Map<String, dynamic>;
      language = data['language'] ?? 'English';
      spokenLocale = (data['spokenLocale'] as String?) ?? 'en-IN';
      speakReplies = data['speakReplies'] == true;
      aiContextConsent = data['aiContextConsent'] == true;
      aiSummaryConsent = data['aiSummaryConsent'] == true;
      aiFallbackConsent = data['aiFallbackConsent'] == true;
      eveningCheckIn = data['eveningCheckIn'] == true;
      start = data['start'] ?? start;
      end = data['end'] ?? end;
      enabled = data['enabled'] ?? true;
      // One-time migration off the old discreet=true default so testers see alarm subjects.
      // Any explicit toggle saved after v3.3.2 is preserved forever.
      discreet = data['discreetDefaultV332'] == true
          ? (data['discreet'] ?? false)
          : false;
      reduced = data['reduced'] ?? false;
      large = data['large'] ?? false;
      dark = data['dark'] == true;
      followDevice = data.containsKey('followDevice')
          ? data['followDevice'] == true
          : true;
      allowed = data['allowed'] == true;
      exactAllowed = data['exactAllowed'] != false;
      fullScreenAllowed = data['fullScreenAllowed'] != false;
      alarmChannelAllowed = data['alarmChannelAllowed'] != false;
      final rows = data['entries'] as Map<String, dynamic>?;
      rows?.forEach((id, row) {
        if (!enableShared && id.startsWith('ws:')) return;
        final map = row as Map<String, dynamic>;
        _choices[id] = map['at'] as int;
        _configs[id] = ReminderConfig.fromJson(map);
        _originalDue[id] = map['due'] as int;
      });
      ready = true;
      warning = null;
      if (_tasks != null) updateTasks(_tasks!);
    } catch (_) {
      warning = 'Device settings unavailable. Tasks can still be saved.';
    }
    if (!_closed) notifyListeners();
  }

  void choose(String id, DateTime? at) {
    if (at == null) {
      chooseConfig(id, null);
      return;
    }
    final existing = _configs[id];
    chooseConfig(
      id,
      existing == null ? ReminderConfig(at: at) : existing.copyWith(at: at),
    );
  }

  void chooseConfig(String id, ReminderConfig? config) {
    _originalDue.remove(id);
    if (config == null) {
      _choices.remove(id);
      _configs.remove(id);
    } else {
      _choices[id] = config.at.millisecondsSinceEpoch;
      _configs[id] = config;
    }
  }

  /// V2-16 / V2.5-06: Reconciles namespaced accepted shared assignments for local alerts.
  /// Ignored in personal-only builds (`ENABLE_SHARED=false`).
  void setSharedReminders(List<PersonalTask> shared) {
    if (_closed || !enableShared) return;
    _sharedReminders = List.unmodifiable(shared);
    if (!ready) return;
    final sharedIds = {for (final item in shared) item.id};
    _choices.removeWhere(
      (id, _) => id.startsWith('ws:') && !sharedIds.contains(id),
    );
    _configs.removeWhere(
      (id, _) => id.startsWith('ws:') && !sharedIds.contains(id),
    );
    _originalDue.removeWhere(
      (id, _) => id.startsWith('ws:') && !sharedIds.contains(id),
    );
    for (final item in shared) {
      final due = item.draft.instant?.millisecondsSinceEpoch;
      if (due == null) continue;
      final previous = _originalDue[item.id];
      if (previous != null && previous != due) {
        _choices.remove(item.id);
        _configs.remove(item.id);
      }
      if (_choices.containsKey(item.id)) {
        _originalDue[item.id] = due;
      }
    }
    unawaited(sync());
  }

  /// Call only with the full confirmed list, never a filtered tab or an unsaved draft.
  void updateTasks(List<PersonalTask> tasks) {
    _tasks = tasks;
    if (!ready || _closed) return;
    final timed = <String>{};
    for (final task in tasks) {
      final due = task.draft.instant?.millisecondsSinceEpoch;
      if (due == null) continue;
      timed.add(task.id);
      // A different deadline from another session invalidates the local choice.
      final previous = _originalDue[task.id];
      if (previous != null && previous != due) {
        _choices.remove(task.id);
        _configs.remove(task.id);
      }
      if (_choices.containsKey(task.id)) _originalDue[task.id] = due;
    }
    _choices.removeWhere(
      (id, _) => !id.startsWith('ws:') && !timed.contains(id),
    );
    _configs.removeWhere(
      (id, _) => !id.startsWith('ws:') && !timed.contains(id),
    );
    _originalDue.removeWhere(
      (id, _) => !id.startsWith('ws:') && !_choices.containsKey(id),
    );
    unawaited(sync());
  }

  Future<void> sync() async {
    final tasks = _tasks;
    if (_closed || !ready || tasks == null) return;
    final combined = enableShared ? [...tasks, ..._sharedReminders] : tasks;
    final revision = ++_revision;
    final data = {
      'language': language,
      'spokenLocale': spokenLocale,
      'speakReplies': speakReplies,
      'aiContextConsent': aiContextConsent,
      'aiSummaryConsent': aiSummaryConsent,
      'aiFallbackConsent': aiFallbackConsent,
      'eveningCheckIn': eveningCheckIn,
      'sharedEnabled': enableShared,
      'start': start,
      'end': end,
      'enabled': enabled,
      'discreet': discreet,
      'discreetDefaultV332': true,
      'reduced': reduced,
      'large': large,
      'dark': dark,
      'followDevice': followDevice,
      'entries': {
        for (final task in combined)
          if (_choices.containsKey(task.id) &&
              (enableShared || !task.id.startsWith('ws:')))
            task.id:
                (_configs[task.id] ??
                        ReminderConfig(
                          at: DateTime.fromMillisecondsSinceEpoch(
                            _choices[task.id]!,
                          ),
                        ))
                    .toEntryJson(task, discreet),
      },
    };
    try {
      final raw = await _channel.invokeMethod<String>('sync', {
        'owner': owner,
        'data': jsonEncode(data),
      });
      if (_closed || revision != _revision) return;
      final parsed = jsonDecode(raw!) as Map<String, dynamic>;
      allowed = parsed['allowed'] == true;
      exactAllowed = parsed['exactAllowed'] != false;
      fullScreenAllowed = parsed['fullScreenAllowed'] != false;
      alarmChannelAllowed = parsed['alarmChannelAllowed'] != false;
      warning = null;
    } catch (_) {
      if (_closed || revision != _revision) return;
      warning = 'Device changes not confirmed. Check reminders in Settings and retry.';
    }
    notifyListeners();
  }

  void change(VoidCallback edit) {
    if (_closed || !ready) return;
    edit();
    notifyListeners();
    unawaited(sync());
  }

  Future<void> permission() async {
    try {
      allowed = await _channel.invokeMethod<bool>('permission') ?? false;
      await sync();
    } catch (_) {
      if (!_closed) {
        warning = 'Could not request notifications. Check Android settings.';
        notifyListeners();
      }
    }
  }

  Future<void> settings() async {
    try {
      await _channel.invokeMethod<void>('settings');
    } catch (_) {
      if (!_closed) {
        warning =
            'Open Android settings and choose Apps → Kaamdown → Notifications.';
        notifyListeners();
      }
    }
  }

  Future<void> exactAlarmSettings() async {
    try {
      await _channel.invokeMethod<void>('exactSettings');
    } catch (_) {
      if (!_closed) {
        warning = 'Open Android settings and choose Apps → Kaamdown → Alarms & reminders.';
        notifyListeners();
      }
    }
  }

  Future<void> fullScreenAlarmSettings() async {
    try {
      await _channel.invokeMethod<void>('fullScreenSettings');
    } catch (_) {
      if (!_closed) {
        warning = 'Open Android settings and choose Apps → Kaamdown → Notifications → Full-screen notifications.';
        notifyListeners();
      }
    }
  }

  Future<List<AlarmSoundOption>> listAlarmSounds() async {
    try {
      final rows = await _channel.invokeListMethod<dynamic>('alarmSounds');
      if (rows != null && rows.isNotEmpty) {
        return [
          for (final item in rows)
            if (item is Map)
              AlarmSoundOption(
                uri: (item['uri'] as String?) ?? '',
                title: (item['title'] as String?) ?? 'Device default',
              ),
        ];
      }
    } catch (_) {
      // Fallback safely when ringtone enumeration is unavailable.
    }
    return const [AlarmSoundOption(uri: '', title: 'Device default')];
  }

  Future<void> stopRingingAlarm() async {
    try {
      await _channel.invokeMethod<void>('stopAlarm');
    } catch (_) {
      // Ignore on unsupported hosts.
    }
  }

  Future<void> signOut() async {
    _closed = true;
    _clearSessionMedia();
    try {
      await _channel.invokeMethod<String>('close', {'owner': owner});
    } on MissingPluginException {
      // No local scheduling on this platform.
    } on PlatformException {
      // Account removal must still proceed if device storage is unavailable.
    }
  }

  @override
  void dispose() {
    _closed = true;
    _clearSessionMedia();
    super.dispose();
  }
}

class ProfileScope extends InheritedNotifier<DeviceProfile> {
  const ProfileScope({
    required DeviceProfile profile,
    required this.onSignOut,
    this.onRecover,
    required super.child,
    super.key,
  }) : super(notifier: profile);

  final VoidCallback onSignOut;
  final VoidCallback? onRecover;

  static DeviceProfile? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProfileScope>()?.notifier;
}
