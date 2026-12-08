import 'package:flutter/material.dart';

/// Displays "Page X of Y" progress and an interactive page seek bar.
class PageSeekBar extends StatefulWidget {
  const PageSeekBar({
    super.key,
    required this.currentPageIndex,
    required this.pageCount,
    required this.onPageSelected,
  });

  final int currentPageIndex;
  final int pageCount;
  final ValueChanged<int> onPageSelected;

  @override
  State<PageSeekBar> createState() => _PageSeekBarState();
}

class _PageSeekBarState extends State<PageSeekBar> {
  double? _draggingValue;

  @override
  Widget build(BuildContext context) {
    final maxPageIndex = (widget.pageCount - 1).clamp(0, 1000000);
    final displayedIndex =
        (_draggingValue ?? widget.currentPageIndex.toDouble())
            .round()
            .clamp(0, maxPageIndex);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                'Page ${displayedIndex + 1} of ${widget.pageCount}',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              Text(
                '${(((displayedIndex + 1) / widget.pageCount) * 100).round()}%',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
          if (widget.pageCount > 1)
            Slider(
              value: (_draggingValue ?? widget.currentPageIndex.toDouble())
                  .clamp(0, maxPageIndex.toDouble()),
              min: 0,
              max: maxPageIndex.toDouble(),
              divisions: maxPageIndex,
              label: 'Page ${displayedIndex + 1}',
              onChanged: (value) {
                setState(() => _draggingValue = value);
              },
              onChangeEnd: (value) {
                final target = value.round();
                setState(() => _draggingValue = null);
                if (target != widget.currentPageIndex) {
                  widget.onPageSelected(target);
                }
              },
            ),
        ],
      ),
    );
  }
}
