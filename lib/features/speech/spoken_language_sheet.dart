import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import 'spoken_languages.dart';

/// Opens the reusable searchable Spoken Language & Offline Language Packs sheet.
Future<String?> showSpokenLanguageSheet(
  BuildContext context, {
  required String selectedLocale,
  SpeechPackController? controller,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SpokenLanguageSheet(
      selectedLocale: selectedLocale,
      externalController: controller,
    ),
  );
}

class _SpokenLanguageSheet extends StatefulWidget {
  const _SpokenLanguageSheet({
    required this.selectedLocale,
    this.externalController,
  });

  final String selectedLocale;
  final SpeechPackController? externalController;

  @override
  State<_SpokenLanguageSheet> createState() => _SpokenLanguageSheetState();
}

class _SpokenLanguageSheetState extends State<_SpokenLanguageSheet> {
  final _search = TextEditingController();
  late final SpeechPackController _packs =
      widget.externalController ?? SpeechPackController();
  late final bool _ownsController = widget.externalController == null;
  late final AppLifecycleListener _lifecycle;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _packs.addListener(_onPacksChanged);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (mounted) unawaited(_packs.refresh(locale: widget.selectedLocale));
      },
    );
    unawaited(_packs.refresh(locale: widget.selectedLocale));
  }

  void _onPacksChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _packs.removeListener(_onPacksChanged);
    if (_ownsController) _packs.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _confirmAndDownload(LanguagePackEntry entry) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text('Download ${entry.language.englishName}?'),
        content: const Text(
          'An internet connection is required once to download this offline speech pack through Android. After installation, speech stays on your device.',
        ),
        actions: [
          PaperButton(
            'Cancel',
            onPressed: () => Navigator.pop(dialogContext, false),
          ),
          PaperButton(
            'Download',
            highlighted: true,
            onPressed: () => Navigator.pop(dialogContext, true),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    await _packs.download(entry.language.locale);
  }

  bool _matches(LanguagePackEntry e) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return e.language.nativeName.toLowerCase().contains(q) ||
        e.language.englishName.toLowerCase().contains(q) ||
        e.language.locale.toLowerCase().contains(q);
  }

  Widget _groupHeader(BuildContext context, String label) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: HoneyPot.type(
          12,
          800,
          color: HoneyPot.mutedInk(context),
          spacing: 0.6,
        ),
      ),
    ),
  );

  Widget _entryRow(BuildContext context, LanguagePackEntry entry) {
    final isSelected =
        entry.language.locale.replaceAll('_', '-').toLowerCase() ==
        widget.selectedLocale.replaceAll('_', '-').toLowerCase();
    final disabled =
        entry.status == LanguagePackStatus.unsupported ||
        entry.status == LanguagePackStatus.onlineOnly;

    Widget trailing;
    switch (entry.status) {
      case LanguagePackStatus.installed:
        trailing = Icon(
          isSelected ? Icons.check_circle : Icons.check_circle_outline,
          color: const Color(0xFF2F8A7C),
        );
      case LanguagePackStatus.available:
        trailing = PaperButton(
          'Download',
          subtle: true,
          horizontalPadding: 10,
          icon: const Icon(Icons.download_outlined, size: 17),
          onPressed: () => _confirmAndDownload(entry),
        );
      case LanguagePackStatus.downloading:
        trailing = SizedBox(
          width: 72,
          child: entry.progress == null
              ? const LinearProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LinearProgressIndicator(value: entry.progress! / 100.0),
                    Text('${entry.progress}%', style: HoneyPot.type(12, 700)),
                  ],
                ),
        );
      case LanguagePackStatus.scheduled:
        trailing = Icon(
          Icons.schedule_outlined,
          color: HoneyPot.mutedInk(context),
        );
      case LanguagePackStatus.failed:
        trailing = PaperButton(
          'Retry',
          subtle: true,
          horizontalPadding: 10,
          onPressed: () => _confirmAndDownload(entry),
        );
      case LanguagePackStatus.onlineOnly:
      case LanguagePackStatus.unsupported:
        trailing = Icon(
          Icons.cloud_off_outlined,
          color: HoneyPot.mutedInk(context),
        );
      case LanguagePackStatus.unknown:
        trailing = Icon(
          isSelected ? Icons.check : Icons.chevron_right,
          color: HoneyPot.mutedInk(context),
        );
    }

    return Semantics(
      selected: isSelected,
      enabled: !disabled,
      child: InkWell(
        onTap: disabled
            ? null
            : () {
                if (entry.status == LanguagePackStatus.available) {
                  unawaited(_confirmAndDownload(entry));
                  return;
                }
                Navigator.pop(context, entry.language.locale);
              },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? HoneyPot.softSurface(context) : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            spacing: 10,
            children: [
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                size: 20,
                color: disabled
                    ? HoneyPot.mutedInk(context).withValues(alpha: 0.5)
                    : HoneyPot.ink(context),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      entry.language.fullLabel,
                      style: HoneyPot.type(
                        15,
                        isSelected ? 750 : 650,
                        color: disabled
                            ? HoneyPot.mutedInk(context)
                            : HoneyPot.ink(context),
                      ),
                    ),
                    Text(
                      entry.errorDetail == null
                          ? entry.status.label
                          : '${entry.status.label} · ${entry.errorDetail}',
                      style: HoneyPot.type(
                        13,
                        500,
                        color: entry.status == LanguagePackStatus.failed
                            ? Theme.of(context).colorScheme.error
                            : HoneyPot.mutedInk(context),
                      ),
                    ),
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _packs.entries.where(_matches).toList();
    final normSelected = widget.selectedLocale
        .replaceAll('_', '-')
        .toLowerCase();
    final selected = all
        .where(
          (e) =>
              e.language.locale.replaceAll('_', '-').toLowerCase() ==
              normSelected,
        )
        .toList();
    final installed = all
        .where(
          (e) =>
              e.status == LanguagePackStatus.installed && !selected.contains(e),
        )
        .toList();
    final downloadable = all
        .where(
          (e) =>
              (e.status == LanguagePackStatus.available ||
                  e.status == LanguagePackStatus.downloading ||
                  e.status == LanguagePackStatus.scheduled ||
                  e.status == LanguagePackStatus.failed ||
                  e.status == LanguagePackStatus.unknown) &&
              !selected.contains(e),
        )
        .toList();
    final unavailable = all
        .where(
          (e) =>
              (e.status == LanguagePackStatus.onlineOnly ||
                  e.status == LanguagePackStatus.unsupported) &&
              !selected.contains(e),
        )
        .toList();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.heightOf(context) * 0.84,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Text('Spoken language', style: HoneyPot.type(20, 800)),
              Text(
                'Sets your offline speech recognition model only. App language and task language stay separate.',
                style: HoneyPot.type(
                  13,
                  500,
                  color: HoneyPot.mutedInk(context),
                ),
              ),
              TextField(
                controller: _search,
                onChanged: (v) => setState(() => _query = v.trim()),
                decoration: InputDecoration(
                  hintText: 'Search languages…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
              ),
              if (_packs.checking) const LinearProgressIndicator(),
              if (_packs.note != null)
                Text(
                  _packs.note!,
                  style: HoneyPot.type(
                    13,
                    600,
                    color: HoneyPot.mutedInk(context),
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (selected.isNotEmpty) ...[
                      _groupHeader(context, 'SELECTED'),
                      for (final e in selected) _entryRow(context, e),
                    ],
                    if (installed.isNotEmpty) ...[
                      _groupHeader(context, 'INSTALLED OFFLINE'),
                      for (final e in installed) _entryRow(context, e),
                    ],
                    if (downloadable.isNotEmpty) ...[
                      _groupHeader(
                        context,
                        _packs.enumerationSupported
                            ? 'AVAILABLE TO DOWNLOAD'
                            : 'PRIORITY LANGUAGES',
                      ),
                      for (final e in downloadable) _entryRow(context, e),
                    ],
                    if (unavailable.isNotEmpty) ...[
                      _groupHeader(context, 'ONLINE ONLY / UNSUPPORTED'),
                      for (final e in unavailable) _entryRow(context, e),
                    ],
                    if (all.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'No matching languages found.',
                          textAlign: TextAlign.center,
                          style: HoneyPot.type(
                            14,
                            500,
                            color: HoneyPot.mutedInk(context),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  PaperButton(
                    'Manage language packs',
                    link: true,
                    icon: const Icon(Icons.settings_outlined, size: 18),
                    onPressed: _packs.openSystemSettings,
                  ),
                  PaperButton(
                    'Refresh',
                    subtle: true,
                    horizontalPadding: 12,
                    onPressed: () =>
                        _packs.refresh(locale: widget.selectedLocale),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
