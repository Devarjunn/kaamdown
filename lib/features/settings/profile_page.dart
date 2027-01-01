import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/writing_direction.dart';
import '../tasks/personal_schedule.dart';
import '../tasks/task_filter.dart';
import 'avatar_crop_page.dart';
import 'device_profile.dart';
import 'profile_media.dart';
import 'settings_page.dart';

/// Derive up to two uppercase initials from a display name, when present.
String? profileInitials(String? name) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final parts = trimmed
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return null;
  String firstGlyph(String word) =>
      String.fromCharCode(word.runes.first).toUpperCase();
  if (parts.length == 1) return firstGlyph(parts.first);
  return '${firstGlyph(parts.first)}${firstGlyph(parts.last)}';
}

/// Preserves natural aspect ratio (never stretches rectangular photos into squares).
ImageProvider boundedAvatarImage(Uint8List bytes) =>
    ResizeImage(MemoryImage(bytes), width: 512, policy: ResizeImagePolicy.fit);

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    this.initialScrollOffset = 0,
    this.photo,
    this.onEdit,
    this.timeZone,
    this.picker,
    super.key,
  });

  final double initialScrollOffset;
  final ImageProvider? photo;
  final VoidCallback? onEdit;
  final String? timeZone;
  final AvatarPicker? picker;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();

  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: widget.initialScrollOffset,
  );
  bool _openingFilter = false;
  bool _editing = false;
  bool _picking = false;
  bool _saving = false;
  bool _photoDirty = false;
  String _initialDraftName = '';
  Uint8List? _draftPhotoBytes;
  String? _draftPhotoMime;
  String? _editorError;
  bool _draftRemovePhoto = false;

  @override
  void dispose() {
    _scroll.dispose();
    _nameController.dispose();
    super.dispose();
  }

  bool get _isDirty =>
      _editing &&
      (_nameController.text.trim() != _initialDraftName.trim() || _photoDirty);

  void _startEdit(DeviceProfile profile) {
    if (widget.onEdit != null) {
      widget.onEdit!();
      return;
    }
    _initialDraftName = profile.displayName ?? '';
    _nameController.text = _initialDraftName;
    _draftPhotoBytes = profile.photoBytes;
    _draftPhotoMime = profile.photoMime;
    _draftRemovePhoto = false;
    _photoDirty = false;
    _editorError = null;
    setState(() => _editing = true);
  }

  void _cancelEditImmediate() {
    setState(() {
      _editing = false;
      _picking = false;
      _saving = false;
      _photoDirty = false;
      _draftRemovePhoto = false;
      _draftPhotoBytes = null;
      _draftPhotoMime = null;
      _editorError = null;
    });
  }

  Future<bool> _confirmDiscard(BuildContext context) async {
    if (!_isDirty) {
      _cancelEditImmediate();
      return true;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Discard profile changes?'),
        content: const Text(
          'Your unsaved name and photo changes will be lost.',
        ),
        actions: [
          PaperButton(
            'Keep editing',
            onPressed: () => Navigator.pop(context, false),
          ),
          PaperButton('Discard', onPressed: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (discard == true && mounted) {
      _cancelEditImmediate();
      return true;
    }
    return false;
  }

  Future<bool> _canDecodeImage(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      frame.image.dispose();
      codec.dispose();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _choosePhoto(DeviceProfile profile) async {
    if (_picking || _saving) return;
    final picker =
        widget.picker ?? profile.avatarPicker ?? const AndroidAvatarPicker();
    final gen = profile.generation;
    setState(() {
      _picking = true;
      _editorError = null;
    });
    try {
      final picked = await picker.pick();
      if (!mounted || !_editing || profile.generation != gen) return;
      if (picked == null) {
        setState(() => _picking = false);
        return;
      }
      final mime = validateAvatarBytes(picked.bytes);
      Uint8List finalBytes = picked.bytes;
      String finalMime = mime;

      // Open Instagram-style circular cropper for decodable photos so nothing stretches.
      if (await _canDecodeImage(picked.bytes) && mounted) {
        final cropped = await Navigator.of(context).push<Uint8List>(
          MaterialPageRoute<Uint8List>(
            fullscreenDialog: true,
            builder: (_) => AvatarCropPage(bytes: picked.bytes),
          ),
        );
        if (!mounted || !_editing || profile.generation != gen) return;
        if (cropped == null) {
          setState(() => _picking = false);
          return;
        }
        finalBytes = cropped;
        finalMime = 'image/png';
      }

      if (!mounted || !_editing || profile.generation != gen) return;
      setState(() {
        _draftPhotoBytes = finalBytes;
        _draftPhotoMime = finalMime;
        _draftRemovePhoto = false;
        _photoDirty = true;
        _picking = false;
      });
    } on AvatarValidationException catch (error) {
      if (!mounted || !_editing || profile.generation != gen) return;
      setState(() {
        _editorError = error.message;
        _picking = false;
      });
    } on PlatformException catch (error) {
      if (!mounted || !_editing || profile.generation != gen) return;
      setState(() {
        _editorError =
            error.message ?? 'Could not pick that photo. Try another image.';
        _picking = false;
      });
    } catch (_) {
      if (!mounted || !_editing || profile.generation != gen) return;
      setState(() {
        _editorError = 'Could not read that photo. Try another image.';
        _picking = false;
      });
    }
  }

  void _removePhoto() {
    if (_picking || _saving) return;
    setState(() {
      _draftPhotoBytes = null;
      _draftPhotoMime = null;
      _draftRemovePhoto = true;
      _photoDirty = true;
      _editorError = null;
    });
  }

  Future<void> _saveEdit(DeviceProfile profile) async {
    if (_saving || _picking) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final trimmedName = _nameController.text.trim();
    final hasStorage = profile.hasRemoteStorage;

    if (hasStorage && _draftRemovePhoto && profile.remotePhotoPath != null) {
      final confirmRemove = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Remove saved photo?'),
          content: const Text(
            'This removes your profile photo from your private storage across devices.',
          ),
          actions: [
            PaperButton(
              'Keep photo',
              onPressed: () => Navigator.pop(context, false),
            ),
            PaperButton(
              'Remove photo',
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      );
      if (confirmRemove != true || !mounted) return;
    }

    setState(() {
      _saving = true;
      _editorError = null;
    });
    final gen = profile.generation;
    try {
      if (hasStorage && _photoDirty) {
        if (_draftRemovePhoto) {
          await profile.removeRemoteAvatar();
        } else if (_draftPhotoBytes != null && _draftPhotoMime != null) {
          await profile.saveRemoteAvatar(_draftPhotoBytes!, _draftPhotoMime!);
        }
        if (!mounted || profile.generation != gen) return;
        profile.saveSessionProfile(
          displayName: trimmedName,
          photoBytes: profile.photoBytes,
          photoMime: profile.photoMime,
          photoCleared: _draftRemovePhoto,
        );
      } else {
        profile.saveSessionProfile(
          displayName: trimmedName,
          photoBytes: _draftPhotoBytes,
          photoMime: _draftPhotoMime,
          photoCleared: _draftRemovePhoto,
        );
      }
      if (!mounted || profile.generation != gen) return;
      _cancelEditImmediate();
    } catch (_) {
      if (!mounted || profile.generation != gen) return;
      setState(() {
        _saving = false;
        _editorError = 'Could not save your photo. Your previous photo is kept. Try again.';
      });
    }
  }

  Future<void> _confirm(
    BuildContext context,
    VoidCallback action, {
    bool recover = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(recover ? 'Sign out to reset your password?' : 'Sign out?'),
        content: Text(
          recover
              ? 'Reminders will pause. On the next screen, enter your email to request a reset link.'
              : 'Reminders on this phone will pause until you sign in again.',
        ),
        actions: [
          PaperButton('Cancel', onPressed: () => Navigator.pop(context, false)),
          PaperButton(
            recover ? 'Sign out and continue' : 'Sign out',
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) action();
  }

  void _openFilter(
    BuildContext context,
    PersonalScope? personal,
    TaskFilter filter,
  ) {
    if (_openingFilter || _editing) return;
    final openFilter = personal?.openFilter;
    if (openFilter == null) {
      showUnavailable(context, '${filter.label} tasks');
      return;
    }
    _openingFilter = true;
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    if (Navigator.canPop(context)) Navigator.pop(context);
    openFilter(filter, offset);
  }

  void _openSettings(SettingsSection section) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(initialSection: section),
      ),
    );
  }

  Future<void> _closeWindow() async {
    if (_editing) {
      if (_saving) return;
      await _confirmDiscard(context);
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final profile = ProfileScope.of(context)!;
    final scope = context.getInheritedWidgetOfExactType<ProfileScope>()!;
    final personal = context
        .dependOnInheritedWidgetOfExactType<PersonalScope>();
    final zone = widget.timeZone ?? DateTime.now().timeZoneName;

    final effectivePhoto = _editing
        ? (_draftPhotoBytes == null
              ? null
              : boundedAvatarImage(_draftPhotoBytes!))
        : (profile.photoBytes != null
              ? boundedAvatarImage(profile.photoBytes!)
              : widget.photo);

    final rawName = profile.displayName?.trim() ?? '';
    final hasName = rawName.isNotEmpty;
    final displayName = hasName ? rawName : 'Personal account';
    final initials = hasName ? profileInitials(rawName) : null;
    final languageText = profile.ready
        ? profile.language
        : profile.warning != null
        ? 'Unavailable'
        : 'Loading…';

    return PopScope<void>(
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _editing && !_saving) {
          _confirmDiscard(context);
        }
      },
      child: Scaffold(
        backgroundColor: HoneyPot.surface(context),
        body: SafeArea(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Clean top bar: Profile title + single close action.
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text('Profile', style: HoneyPot.type(22, 800)),
                      ),
                    ),
                    _BlockIconButton(
                      icon: Icons.close,
                      tooltip: 'Close profile',
                      onTap: _closeWindow,
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Centered identity hero.
                Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  spacing: 6,
                  children: [
                    _ProfileAvatar(
                      displayName: displayName,
                      initials: initials,
                      photo: effectivePhoto,
                      size: 88,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      displayName,
                      textAlign: TextAlign.center,
                      textDirection: hasName
                          ? writingDirection(displayName)
                          : null,
                      style: HoneyPot.type(24, 800, height: 1.2),
                    ),
                    if (profile.email case final email?)
                      Text(
                        email,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.ltr,
                        style: HoneyPot.type(
                          14,
                          500,
                          color: HoneyPot.mutedInk(context),
                        ),
                      ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      children: [
                        Text(
                          languageText,
                          style: HoneyPot.type(
                            13,
                            600,
                            color: HoneyPot.mutedInk(context),
                          ),
                        ),
                        Text(
                          '·',
                          style: HoneyPot.type(
                            13,
                            600,
                            color: HoneyPot.mutedInk(context),
                          ),
                        ),
                        Text(
                          zone,
                          style: HoneyPot.type(
                            13,
                            600,
                            color: HoneyPot.mutedInk(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (!_editing)
                      PaperButton(
                        'Edit profile',
                        subtle: true,
                        horizontalPadding: 18,
                        icon: const Icon(Icons.edit_outlined, size: 17),
                        onPressed: () => _startEdit(profile),
                      ),
                  ],
                ),

                if (_editing) ...[
                  const SizedBox(height: 16),
                  _InlineProfileEditor(
                    formKey: _formKey,
                    nameController: _nameController,
                    displayName: _nameController.text.trim().isEmpty
                        ? 'Personal account'
                        : _nameController.text.trim(),
                    photo: effectivePhoto,
                    hasPhoto: _draftPhotoBytes != null,
                    remoteStorage: profile.hasRemoteStorage,
                    picking: _picking,
                    saving: _saving,
                    error: _editorError,
                    onChoosePhoto: () => _choosePhoto(profile),
                    onRemovePhoto: _removePhoto,
                    onSave: () => _saveEdit(profile),
                    onCancel: () => _confirmDiscard(context),
                  ),
                ],

                const SizedBox(height: 22),

                // Personal planner summary card matching Tasks destinations: Open | Upcoming | Done.
                _PlannerSummarySection(
                  profile: profile,
                  schedule: personal?.schedule,
                  onOpenFilter: (filter) =>
                      _openFilter(context, personal, filter),
                ),

                const SizedBox(height: 20),

                // Clean single account actions list (no redundant secondary drawer).
                Container(
                  decoration: HoneyPot.groupedCard(context),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      _SettingsNavRow(
                        icon: Icons.settings_outlined,
                        label: 'Settings',
                        onTap: () => _openSettings(SettingsSection.planner),
                      ),
                      if (scope.onRecover case final recover?) ...[
                        Divider(
                          height: 1,
                          color: HoneyPot.dividerColor(context),
                        ),
                        _SettingsNavRow(
                          icon: Icons.lock_reset,
                          label: 'Reset password',
                          onTap: () =>
                              _confirm(context, recover, recover: true),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _confirm(context, scope.onSignOut),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        spacing: 10,
                        children: [
                          const Icon(Icons.logout, size: 20),
                          Flexible(
                            child: Text(
                              'Sign out',
                              style: HoneyPot.type(16, 650),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BlockIconButton extends StatelessWidget {
  const _BlockIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: tooltip,
      child: Material(
        color: HoneyPot.surface(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: HoneyPot.outline(context),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(dimension: 48, child: Icon(icon, size: 22)),
        ),
      ),
    ),
  );
}

class _SettingsNavRow extends StatelessWidget {
  const _SettingsNavRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 21),
            const SizedBox(width: 14),
            Expanded(child: Text(label, style: HoneyPot.type(16, 650))),
            Icon(
              Icons.chevron_right,
              size: 20,
              color: HoneyPot.mutedInk(context),
            ),
          ],
        ),
      ),
    ),
  );
}

class _InlineProfileEditor extends StatelessWidget {
  const _InlineProfileEditor({
    required this.formKey,
    required this.nameController,
    required this.displayName,
    required this.photo,
    required this.hasPhoto,
    required this.remoteStorage,
    required this.picking,
    required this.saving,
    required this.error,
    required this.onChoosePhoto,
    required this.onRemovePhoto,
    required this.onSave,
    required this.onCancel,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController nameController;
  final String displayName;
  final ImageProvider? photo;
  final bool hasPhoto, remoteStorage, picking, saving;
  final String? error;
  final VoidCallback onChoosePhoto, onRemovePhoto, onSave, onCancel;

  @override
  Widget build(BuildContext context) {
    final busy = picking || saving;
    return Container(
      decoration: HoneyPot.paper(context, 16),
      padding: const EdgeInsets.all(16),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Semantics(
              header: true,
              child: Text('Edit profile', style: HoneyPot.type(19, 800)),
            ),
            Text(
              remoteStorage
                  ? 'Photo changes save across devices. Name changes last for this session.'
                  : 'Name and photo changes last for this session.',
              style: HoneyPot.type(14, 650),
            ),
            Center(
              child: _ProfileAvatar(
                displayName: displayName,
                initials: profileInitials(displayName),
                photo: photo,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                PaperButton(
                  'Choose photo',
                  onPressed: busy ? () {} : onChoosePhoto,
                ),
                if (hasPhoto)
                  PaperButton(
                    'Remove photo',
                    link: true,
                    onPressed: busy ? () {} : onRemovePhoto,
                  ),
              ],
            ),
            TextFormField(
              controller: nameController,
              enabled: !busy,
              textDirection: writingDirection(nameController.text),
              style: HoneyPot.type(16, 650),
              decoration: InputDecoration(
                labelText: 'Display name',
                enabledBorder: OutlineInputBorder(
                  borderSide: HoneyPot.outline(context),
                  borderRadius: BorderRadius.circular(12),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              validator: (value) {
                if ((value ?? '').trim().isEmpty) {
                  return 'Enter a display name.';
                }
                return null;
              },
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: HoneyPot.type(
                    15,
                    700,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            if (busy)
              const LinearProgressIndicator(semanticsLabel: 'Updating profile')
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  PaperButton('Save', highlighted: true, onPressed: onSave),
                  PaperButton('Cancel', onPressed: onCancel),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({
    required this.displayName,
    this.initials,
    this.photo,
    this.size = 68,
  });

  final String displayName;
  final String? initials;
  final ImageProvider? photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: HoneyPot.honey,
        shape: BoxShape.circle,
        border: Border.all(color: HoneyPot.ink(context), width: 1.5),
      ),
      alignment: Alignment.center,
      child: initials != null
          ? Text(
              initials!,
              style: HoneyPot.type(
                size * 0.34,
                850,
                color: HoneyPot.teal,
                height: 1.0,
              ),
            )
          : Icon(
              Icons.sentiment_satisfied_outlined,
              size: size * 0.52,
              color: HoneyPot.teal,
            ),
    );

    final avatar = photo == null
        ? fallback
        : ClipOval(
            child: SizedBox.square(
              dimension: size,
              child: Image(
                image: photo!,
                fit: BoxFit.cover,
                width: size,
                height: size,
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
          );

    final label = initials == null
        ? 'Profile avatar for $displayName'
        : 'Profile avatar for $displayName, initials $initials';
    return Semantics(
      container: true,
      image: true,
      label: label,
      excludeSemantics: true,
      child: avatar,
    );
  }
}

class _PlannerSummarySection extends StatelessWidget {
  const _PlannerSummarySection({
    required this.profile,
    required this.schedule,
    required this.onOpenFilter,
  });

  final DeviceProfile profile;
  final PersonalSchedule? schedule;
  final ValueChanged<TaskFilter> onOpenFilter;

  String _reminderStatus() {
    if (!profile.ready) {
      return profile.warning != null
          ? 'Reminders · Unavailable'
          : 'Reminders · Loading…';
    }
    if (!profile.enabled) return 'Reminders · Off';
    if (!profile.allowed) return 'Reminders · Blocked by Android';
    return 'Reminders · On';
  }

  String? _quietHours(BuildContext context) {
    if (!profile.ready || !profile.enabled || profile.start == profile.end) {
      return null;
    }
    final from = clockTime(profile.start).format(context);
    final until = clockTime(profile.end).format(context);
    final overnight = profile.start > profile.end ? ' (overnight)' : '';
    return 'Quiet hours · $from – $until$overnight';
  }

  Widget _tiles(BuildContext context, PersonalSchedule? current) {
    final stacked =
        MediaQuery.widthOf(context) <= 340 || HoneyPot.largeText(context);
    final hasTasks = current != null && current.tasks != null;
    final filters = [TaskFilter.open, TaskFilter.upcoming, TaskFilter.done];
    final items = [
      for (final filter in filters)
        _SummaryTile(
          filter: filter,
          count: hasTasks ? current.count(filter) : null,
          stacked: stacked,
          onTap: () => onOpenFilter(filter),
        ),
    ];
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: items,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final tile in items) Expanded(child: tile)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = dark ? const Color(0xFF103E44) : const Color(0xFFEDF0DC);
    final quiet = _quietHours(context);
    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.fromBorderSide(
          BorderSide(
            color: HoneyPot.ink(context).withValues(alpha: 0.25),
            width: 1.25,
          ),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final stack =
                  constraints.maxWidth < 280 || HoneyPot.largeText(context);
              final header = Semantics(
                header: true,
                child: Text('Personal planner', style: HoneyPot.type(17, 850)),
              );
              final status = Row(
                mainAxisSize: stack ? MainAxisSize.max : MainAxisSize.min,
                spacing: 4,
                children: [
                  const Icon(Icons.notifications_outlined, size: 16),
                  Flexible(
                    child: Text(
                      _reminderStatus(),
                      style: HoneyPot.type(13, 650),
                    ),
                  ),
                ],
              );
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [header, status],
                );
              }
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                spacing: 8,
                children: [
                  header,
                  Flexible(child: status),
                ],
              );
            },
          ),
          if (schedule == null)
            _tiles(context, null)
          else
            ListenableBuilder(
              listenable: schedule!,
              builder: (context, _) => _tiles(context, schedule),
            ),
          if (quiet != null) Text(quiet, style: HoneyPot.type(13, 650)),
        ],
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.filter,
    required this.count,
    required this.stacked,
    required this.onTap,
  });

  final TaskFilter filter;
  final int? count;
  final bool stacked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final countText = count?.toString() ?? '—';
    final spoken = count == null
        ? '${filter.label}, unavailable. Open ${filter.label} in Personal Tasks'
        : '$count ${filter.label}. Open ${filter.label} in Personal Tasks';
    return Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: stacked
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Flexible(
                      child: Text(filter.label, style: HoneyPot.type(16, 750)),
                    ),
                    Text(countText, style: HoneyPot.type(20, 850)),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  spacing: 2,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      spacing: 2,
                      children: [
                        Text(
                          countText,
                          style: HoneyPot.type(26, 850, height: 1.15),
                        ),
                        const Icon(Icons.north_east, size: 14),
                      ],
                    ),
                    Text(
                      filter.label,
                      style: HoneyPot.type(13, 650, height: 1.25),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
