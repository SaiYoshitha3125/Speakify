import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/models/tts_voice.dart';
import 'package:speakify/state/providers.dart';

/// Opens the Voice, Speed (0.5x–3.0x), Pitch (0.5x–2.0x), and Language sheet.
Future<void> showVoiceSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const VoiceSettingsSheet(),
  );
}

class VoiceSettingsSheet extends ConsumerStatefulWidget {
  const VoiceSettingsSheet({super.key});

  @override
  ConsumerState<VoiceSettingsSheet> createState() => _VoiceSettingsSheetState();
}

class _VoiceSettingsSheetState extends ConsumerState<VoiceSettingsSheet> {
  String _selectedLanguageFilter = 'ALL';
  double? _draggingSpeed;
  double? _draggingPitch;

  @override
  Widget build(BuildContext context) {
    final readerState = ref.watch(readerProvider);
    final settingsState = ref.watch(settingsProvider);
    final readerNotifier = ref.read(readerProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final displayedSpeed = _draggingSpeed ?? readerState.speechSpeed;
    final displayedPitch = _draggingPitch ?? readerState.speechPitch;

    final voices = settingsState.availableVoices;
    final languages = <String>{
      'ALL',
      ...voices.map((v) => v.languageCode.toUpperCase()),
    }.toList();

    if (!languages.contains(_selectedLanguageFilter)) {
      _selectedLanguageFilter = 'ALL';
    }

    final filteredVoices = _selectedLanguageFilter == 'ALL'
        ? voices
        : voices
            .where((v) => v.languageCode.toUpperCase() == _selectedLanguageFilter)
            .toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (context, scrollController) {
        return SafeArea(
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: <Widget>[
              Text('Voice & Speech', style: textTheme.titleLarge),
              const SizedBox(height: 16),

              // Speed control (0.5x to 3.0x)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text('Speed', style: textTheme.titleSmall),
                  Text(
                    '${displayedSpeed.toStringAsFixed(2)}x',
                    style: textTheme.titleSmall?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Slider(
                value: displayedSpeed,
                min: AppConstants.minSpeechSpeed,
                max: AppConstants.maxSpeechSpeed,
                divisions: 50,
                label: '${displayedSpeed.toStringAsFixed(2)}x',
                onChanged: (v) => setState(() => _draggingSpeed = v),
                onChangeEnd: (v) {
                  setState(() => _draggingSpeed = null);
                  unawaited(readerNotifier.setSpeed(v));
                },
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: AppConstants.speechSpeedPresets.map((preset) {
                  final selected = (preset - displayedSpeed).abs() < 0.03;
                  return ChoiceChip(
                    label: Text('${preset}x'),
                    selected: selected,
                    onSelected: (_) => unawaited(readerNotifier.setSpeed(preset)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),

              // Pitch control (0.5x to 2.0x)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text('Pitch', style: textTheme.titleSmall),
                  Row(
                    children: <Widget>[
                      Text(
                        '${displayedPitch.toStringAsFixed(2)}x',
                        style: textTheme.titleSmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if ((displayedPitch - 1.0).abs() > 0.02)
                        TextButton(
                          onPressed: () =>
                              unawaited(readerNotifier.setPitch(1.0)),
                          child: const Text('Reset'),
                        ),
                    ],
                  ),
                ],
              ),
              Slider(
                value: displayedPitch,
                min: AppConstants.minSpeechPitch,
                max: AppConstants.maxSpeechPitch,
                divisions: 30,
                label: '${displayedPitch.toStringAsFixed(2)}x',
                onChanged: (v) => setState(() => _draggingPitch = v),
                onChangeEnd: (v) {
                  setState(() => _draggingPitch = null);
                  unawaited(readerNotifier.setPitch(v));
                },
              ),
              const Divider(height: 28),

              // PDF text cleanup & OCR toggles
              Text('PDF Cleanup & OCR', style: textTheme.titleSmall),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Skip headers, footers & page numbers'),
                subtitle: const Text(
                  'Ignores running text in the top and bottom page margins.',
                ),
                value: settingsState.settings.skipHeadersFooters,
                onChanged: (enabled) => unawaited(
                  readerNotifier.updateTextPipelineOptions(
                    skipHeadersFooters: enabled,
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Fix hyphenated line breaks'),
                subtitle: const Text(
                  'Rejoins split words and broken PDF line wraps smoothly.',
                ),
                value: settingsState.settings.fixHyphenation,
                onChanged: (enabled) => unawaited(
                  readerNotifier.updateTextPipelineOptions(
                    fixHyphenation: enabled,
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-OCR scanned pages'),
                subtitle: const Text(
                  'Automatically run offline ML Kit OCR when a page has no text layer.',
                ),
                value: settingsState.settings.autoOcrScannedPages,
                onChanged: (enabled) => unawaited(
                  readerNotifier.updateTextPipelineOptions(
                    autoOcrScannedPages: enabled,
                  ),
                ),
              ),
              const Divider(height: 28),

              // Voice & Language picker header + Install voice action
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text('Voice & Language', style: textTheme.titleSmall),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: 'Refresh installed voices',
                        onPressed: () =>
                            unawaited(readerNotifier.recheckMissingVoice()),
                        icon: const Icon(Icons.refresh, size: 20),
                      ),
                      if (Platform.isAndroid)
                        TextButton.icon(
                          onPressed: () => unawaited(
                            ref
                                .read(systemActionsServiceProvider)
                                .openTtsDataInstaller(),
                          ),
                          icon: const Icon(Icons.download, size: 18),
                          label: const Text('Install Voices'),
                        ),
                    ],
                  ),
                ],
              ),

              if (readerState.missingLanguageCode != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _MissingVoiceCard(
                    languageCode: readerState.missingLanguageCode!,
                    onInstallTap: () => unawaited(
                      ref
                          .read(systemActionsServiceProvider)
                          .openTtsDataInstaller(),
                    ),
                  ),
                ),

              if (settingsState.isLoadingVoices)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (voices.isEmpty)
                _MissingVoiceCard(
                  languageCode: 'default',
                  onInstallTap: () => unawaited(
                    ref
                        .read(systemActionsServiceProvider)
                        .openTtsDataInstaller(),
                  ),
                )
              else ...<Widget>[
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: languages.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final lang = languages[idx];
                      return FilterChip(
                        label: Text(lang),
                        selected: _selectedLanguageFilter == lang,
                        onSelected: (_) {
                          setState(() => _selectedLanguageFilter = lang);
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                ...filteredVoices.map((TtsVoice voice) {
                  final isSelected = readerState.selectedVoice == voice;
                  return ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    selected: isSelected,
                    selectedTileColor:
                        colorScheme.primaryContainer.withValues(alpha: 0.45),
                    leading: Icon(
                      isSelected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: isSelected
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    title: Text(
                      voice.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(voice.normalizedLocale),
                    onTap: () => unawaited(readerNotifier.setVoice(voice)),
                  );
                }),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _MissingVoiceCard extends StatelessWidget {
  const _MissingVoiceCard({
    required this.languageCode,
    required this.onInstallTap,
  });

  final String languageCode;
  final VoidCallback onInstallTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = languageCode == 'default'
        ? 'No TTS voices were found on this device.'
        : 'No voice installed for language "${languageCode.toUpperCase()}".';

    return Card(
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              label,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              Platform.isAndroid
                  ? 'Tap below to open Android Text-to-Speech voice installer, download the voice pack, then tap Refresh.'
                  : 'Open iOS Settings → Accessibility → Spoken Content → Voices to download a voice for this language, then tap Refresh.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
            ),
            if (Platform.isAndroid) ...<Widget>[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: onInstallTap,
                  child: const Text('Install Voice Data'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
