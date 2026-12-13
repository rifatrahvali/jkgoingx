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
    final semanticLabel = isRunning
        ? '$taskName, sayacı durdur'
        : '$taskName, sayacı başlat';
    final labelText = isRunning ? 'Durdur' : 'Başlat';

    final Widget label = Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(child: Text(labelText)),
    );

    final style = FilledButton.styleFrom(
      minimumSize: Size(expand ? double.infinity : 0, 48),
      backgroundColor: colorScheme.surfaceContainerHigh,
      foregroundColor: colorScheme.onSurface,
      iconColor: colorScheme.onSurface,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
    );

    return FilledButton.icon(
      onPressed: isBusy ? null : onPressed,
      style: style,
      icon: Icon(isRunning ? Icons.stop : Icons.play_arrow, size: 18),
      label: label,
    );
  }
}

/// Compact task row with separate detail and timer actions.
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
    final session = summary.activeSession;
    final details = Semantics(
      button: true,
      selected: isSelected ? true : null,
      hint: 'Görev ayrıntılarını aç',
      child: InkWell(
        onTap: onOpenDetail,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      summary.task.name,
                      style: textTheme.titleMedium?.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text(
                    formatDuration(summary.totalDurationAt(nowUtc)),
                    style: textTheme.bodyMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: session == null
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (showTopicTag && summary.topic != null)
                    Text(
                      summary.topic!.name,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              if (session != null) ...[
                const SizedBox(height: 5),
                Semantics(
                  label: nowUtc.isBefore(session.startedAtUtc)
                      ? 'Sayaç açık, cihaz saati geri alınmış olabilir'
                      : 'Sayaç açık',
                  excludeSemantics: true,
                  child: Row(
                    children: [
                      Icon(
                        Icons.circle,
                        size: 6,
                        color: nowUtc.isBefore(session.startedAtUtc)
                            ? colorScheme.error
                            : colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: nowUtc.isBefore(session.startedAtUtc)
                            ? Text(
                                'Sayaç açık · Cihaz saati geri alınmış olabilir',
                                style: textTheme.bodySmall?.copyWith(
                                  fontSize: 13,
                                  color: colorScheme.error,
                                ),
                              )
                            : Text(
                                'Sayaç açık · ${formatElapsed(session.durationAt(nowUtc))}',
                                style: textTheme.bodySmall?.copyWith(
                                  fontSize: 13,
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Ink(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: isSelected ? colorScheme.primary.withValues(alpha: 0.12) : null,
        border: isSelected
            ? Border.all(color: colorScheme.primary.withValues(alpha: 0.35))
            : null,
        gradient: session != null && !isSelected
            ? const RadialGradient(
                center: Alignment(-0.82, 0.25),
                radius: 0.9,
                colors: [Color(0x20FF9E5E), Color(0x00FF9E5E)],
              )
            : null,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (onToggleTimer == null) return details;
          final action = TimerActionButton(
            taskName: summary.task.name,
            isRunning: summary.isRunning,
            isBusy: isBusy,
            onPressed: onToggleTimer!,
          );
          if (constraints.maxWidth < 265 ||
              MediaQuery.textScalerOf(context).scale(16) >= 22) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [details, action, const SizedBox(height: 10)],
            );
          }
          return Row(
            children: [
              Expanded(child: details),
              const SizedBox(width: 12),
              action,
            ],
          );
        },
      ),
    );
  }
}
