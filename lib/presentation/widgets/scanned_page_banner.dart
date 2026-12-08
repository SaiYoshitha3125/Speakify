import 'package:flutter/material.dart';

/// Displayed when a PDF page has no embedded text layer (scanned document or image),
/// offering offline on-device ML Kit OCR extraction or skipping to the next page.
class ScannedPageBanner extends StatelessWidget {
  const ScannedPageBanner({
    super.key,
    required this.pageNumber,
    required this.isRunningOcr,
    required this.canGoNextPage,
    required this.onRunOcr,
    required this.onRunOcrAndPlay,
    required this.onNextPage,
  });

  final int pageNumber;
  final bool isRunningOcr;
  final bool canGoNextPage;
  final VoidCallback onRunOcr;
  final VoidCallback onRunOcrAndPlay;
  final VoidCallback onNextPage;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.document_scanner_outlined,
                  size: 52,
                  color: colorScheme.primary,
                ),
                const SizedBox(height: 14),
                Text(
                  'No text layer on Page $pageNumber',
                  style: textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'This page looks like a scanned image or blank page. Speakify can recognize the text offline on your device using OCR.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                if (isRunningOcr) ...<Widget>[
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(
                    'Recognizing text on device…',
                    style: textTheme.bodySmall,
                  ),
                ] else ...<Widget>[
                  FilledButton.icon(
                    onPressed: onRunOcrAndPlay,
                    icon: const Icon(Icons.auto_fix_high),
                    label: const Text('Run On-Device OCR & Read'),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: onRunOcr,
                        icon: const Icon(Icons.text_snippet_outlined, size: 18),
                        label: const Text('Extract Text Only'),
                      ),
                      if (canGoNextPage)
                        TextButton.icon(
                          onPressed: onNextPage,
                          icon: const Icon(Icons.arrow_forward, size: 18),
                          label: const Text('Next Page'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
