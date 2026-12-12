import 'package:material_ui/material_ui.dart';

import '../../domain/duration_formatter.dart';
import '../../domain/models.dart';

/// Accessible Start/Stop button whose semantics announce task name + action.
class TimerActionButton extends StatelessWidget {
  const TimerActionButton({
    super.key,
    required this.taskName,
    required this.isRunning,
    required this.isBusy,
    required this.onPressed,
    this.expand = false,
  });

  final String taskName;
  final bool isRunning;
  final bool isBusy;
  final VoidCallback onPressed;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semanticLabel =
        isRunning ? '$taskName, sayacı durdur' : '$taskName, sayacı başlat';
    final labelText = isRunning ? 'Durdur' : 'Başlat';

    final Widget label = Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: Text(labelText),
      ),
    );

    final style = isRunning
        ? FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
            minimumSize: Size(expand ? double.infinity : 0, 44),
          )
        : FilledButton.styleFrom(
            backgroundColor: colorScheme.secondaryContainer,
            foregroundColor: colorScheme.onSecondaryContainer,
            minimumSize: Size(expand ? double.infinity : 0, 44),
          );

    return FilledButton.icon(
      onPressed: isBusy ? null : onPressed,
      style: style,
      icon: Icon(isRunning ? Icons.stop : Icons.play_arrow),
      label: label,
    );
  }
}

/// Visual and textual indicator for a currently running session.
class RunningStatusBadge extends StatelessWidget {
  const RunningStatusBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.timelapse,
            size: 16,
            color: colorScheme.onPrimaryContainer,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              'Çalışıyor',
              style: textTheme.labelMedium?.copyWith(
                color: colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Task row card used in both Görevlerim and Tamamlananlar views.
class TaskListItem extends StatelessWidget {
  const TaskListItem({
    super.key,
    required this.summary,
    required this.nowUtc,
    required this.onOpenDetail,
    this.onToggleTimer,
    this.isSelected = false,
    this.isBusy = false,
    this.showTopicTag = false,
  });

  final TaskSummary summary;
  final DateTime nowUtc;
  final VoidCallback onOpenDetail;
  final VoidCallback? onToggleTimer;
  final bool isSelected;
  final bool isBusy;
  final bool showTopicTag;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final totalDuration = summary.totalDurationAt(nowUtc);
    final durationLabel = formatDuration(totalDuration);

    final Color? cardColor;
    final BorderSide borderSide;
    if (isSelected) {
      cardColor = colorScheme.secondaryContainer.withValues(alpha: 0.45);
      borderSide = BorderSide(color: colorScheme.primary, width: 1.5);
    } else if (summary.isRunning) {
      cardColor = colorScheme.primaryContainer.withValues(alpha: 0.28);
      borderSide = BorderSide(color: colorScheme.primary, width: 1.2);
    } else {
      cardColor = null;
      borderSide = BorderSide(color: colorScheme.outlineVariant);
    }

    return Card(
      color: cardColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: borderSide,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scaledFont = MediaQuery.textScalerOf(context).scale(16);
          final useVerticalLayout =
              constraints.maxWidth < 360 || scaledFont >= 22;

          final detailsLink = Semantics(
            button: true,
            hint: 'Görev ayrıntılarını aç',
            child: InkWell(
              onTap: onOpenDetail,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      summary.task.name,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (summary.isRunning) const RunningStatusBadge(),
                        if (showTopicTag && summary.topic != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              summary.topic!.name,
                              style: textTheme.labelMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        Text(
                          durationLabel,
                          style: textTheme.bodyMedium?.copyWith(
                            color: summary.isRunning
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );

          if (onToggleTimer == null) {
            return detailsLink;
          }

          final actionButton = TimerActionButton(
            taskName: summary.task.name,
            isRunning: summary.isRunning,
            isBusy: isBusy,
            onPressed: onToggleTimer!,
          );

          if (useVerticalLayout) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                detailsLink,
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: actionButton,
                  ),
                ),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: detailsLink),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: actionButton,
              ),
            ],
          );
        },
      ),
    );
  }
}
