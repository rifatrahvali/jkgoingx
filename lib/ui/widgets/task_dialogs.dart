import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/clock.dart';
import '../../domain/models.dart';
import '../../domain/time_tracking_service.dart';
import '../formatters/date_time_formatter.dart';

/// Returns the platform-appropriate local storage note shown on first task creation.
String localStorageNotice({bool isWeb = kIsWeb}) {
  if (isWeb) {
    return 'Kayıtların bu tarayıcıda yerel olarak saklanır. '
        'Tarayıcı verilerini temizlersen kayıtların da silinir.';
  }
  return 'Kayıtların yalnızca bu cihazda saklanır. '
      'Uygulamayı veya verisini silersen kayıtların da silinir.';
}

/// Shows the modal form for creating a task with an optional existing or new topic.
Future<TaskItem?> showCreateTaskDialog({
  required BuildContext context,
  required TimeTrackingService service,
  required List<Topic> topics,
  required bool isFirstTask,
  bool? isWide,
}) {
  final form = _CreateTaskDialog(
    service: service,
    topics: topics,
    isFirstTask: isFirstTask,
  );
  // Single measurement source: the caller (Home LayoutBuilder) decides the
  // breakpoint; MediaQuery is only a fallback for direct callers.
  final wide = isWide ?? MediaQuery.sizeOf(context).width >= 720;
  if (!wide) {
    return showModalBottomSheet<TaskItem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .97,
          child: SafeArea(top: false, child: form),
        ),
      ),
    );
  }
  return showDialog<TaskItem>(
    context: context,
    builder: (context) =>
        Dialog(constraints: const BoxConstraints(maxWidth: 510), child: form),
  );
}

/// Shows the modal dialog to rename an existing task.
Future<bool> showRenameTaskDialog({
  required BuildContext context,
  required TimeTrackingService service,
  required TaskItem task,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => _RenameTaskDialog(service: service, task: task),
  );
  return result ?? false;
}

/// Shows the modal dialog to assign, change, or clear a task's topic.
Future<bool> showChangeTopicDialog({
  required BuildContext context,
  required TimeTrackingService service,
  required TaskItem task,
  required List<Topic> topics,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) =>
        _ChangeTopicDialog(service: service, task: task, topics: topics),
  );
  return result ?? false;
}

/// Shows the modal dialog to rename an existing topic.
Future<bool> showRenameTopicDialog({
  required BuildContext context,
  required TimeTrackingService service,
  required Topic topic,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => _RenameTopicDialog(service: service, topic: topic),
  );
  return result ?? false;
}

/// Asks confirmation before permanently deleting a topic. Its tasks become
/// topic-less; the tasks themselves are not deleted.
Future<bool> showDeleteTopicDialog({
  required BuildContext context,
  required String topicName,
}) async {
  final colorScheme = Theme.of(context).colorScheme;
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Konuyu sil'),
      content: SingleChildScrollView(
        child: Text(
          '$topicName konusu silinecek. Bu konudaki görevler konusuz kalacak; '
          'görevlerin kendileri silinmeyecek. Bu işlem geri alınamaz.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          child: const Text('Sil'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Asks confirmation before stopping [activeTaskName] and starting [targetTaskName].
Future<bool> showSwitchTaskDialog({
  required BuildContext context,
  required String activeTaskName,
  required String targetTaskName,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Göreve geçilsin mi?'),
      content: SingleChildScrollView(
        child: Text(
          '$activeTaskName oturumunu durdurup $targetTaskName’e geçilsin mi?',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Geç'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Asks confirmation before storing a session longer than 24 hours, which
/// usually means the device clock jumped forward.
Future<bool> showLongSessionConfirmationDialog({
  required BuildContext context,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Oturum çok uzun görünüyor'),
      content: const SingleChildScrollView(
        child: Text(
          'Bu oturum 24 saatten uzun sürmüş görünüyor. Cihaz saati ileri '
          'alınmış olabilir. Yine de bu süreyi kaydetmek istiyor musun?',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Yine de kaydet'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Asks confirmation before stopping an active timer and completing [taskName].
Future<bool> showCompleteRunningTaskDialog({
  required BuildContext context,
  required String taskName,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Durdur ve tamamla'),
      content: SingleChildScrollView(
        child: Text(
          '$taskName için etkin sayaç çalışıyor. '
          'Sayaç durdurulup görev tamamlansın mı?',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Durdur ve tamamla'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Asks confirmation before permanently deleting a task and all its sessions.
Future<bool> showDeleteTaskDialog({
  required BuildContext context,
  required String taskName,
  required bool isRunning,
}) async {
  final colorScheme = Theme.of(context).colorScheme;
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Görevi sil'),
      content: SingleChildScrollView(
        child: Text(
          '$taskName görevi ve bütün oturumları kalıcı olarak silinecek.'
          '${isRunning ? ' Bu göreve ait etkin sayaç da kaldırılacak.' : ''}'
          ' Bu işlem geri alınamaz.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          child: const Text('Sil'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Shows the session edit & delete dialog.
Future<bool> showEditSessionDialog({
  required BuildContext context,
  required TimeTrackingService service,
  required Clock clock,
  required WorkSession session,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) =>
        _EditSessionDialog(service: service, clock: clock, session: session),
  );
  return result ?? false;
}

enum _TopicMode { none, existing, createNew }

class _TopicSelector extends StatelessWidget {
  const _TopicSelector({
    required this.topics,
    required this.mode,
    required this.selectedTopicId,
    required this.newTopicController,
    required this.newTopicFocusNode,
    required this.onModeChanged,
    required this.onSubmit,
  });

  final List<Topic> topics;
  final _TopicMode mode;
  final String? selectedTopicId;
  final TextEditingController newTopicController;
  final FocusNode newTopicFocusNode;
  final void Function(_TopicMode mode, String? topicId) onModeChanged;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Konu (isteğe bağlı)', style: textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              materialTapTargetSize: MaterialTapTargetSize.padded,
              label: const Text('Konusuz'),
              selected: mode == _TopicMode.none,
              onSelected: (_) => onModeChanged(_TopicMode.none, null),
            ),
            for (final topic in topics)
              ChoiceChip(
                materialTapTargetSize: MaterialTapTargetSize.padded,
                label: Text(topic.name, overflow: TextOverflow.ellipsis),
                selected:
                    mode == _TopicMode.existing && selectedTopicId == topic.id,
                onSelected: (_) => onModeChanged(_TopicMode.existing, topic.id),
              ),
            ChoiceChip(
              materialTapTargetSize: MaterialTapTargetSize.padded,
              label: const Text('Yeni konu'),
              selected: mode == _TopicMode.createNew,
              onSelected: (_) {
                onModeChanged(_TopicMode.createNew, null);
                newTopicFocusNode.requestFocus();
              },
            ),
          ],
        ),
        if (mode == _TopicMode.createNew) ...[
          const SizedBox(height: 12),
          TextFormField(
            controller: newTopicController,
            focusNode: newTopicFocusNode,
            decoration: const InputDecoration(
              labelText: 'Yeni konu adı',
              hintText: 'Örn. Çizim',
            ),
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => onSubmit(),
            validator: (value) {
              if (mode == _TopicMode.createNew &&
                  (value == null || value.trim().isEmpty)) {
                return 'Konu adı boş olamaz.';
              }
              return null;
            },
          ),
        ],
      ],
    );
  }
}

class _DialogErrorBanner extends StatelessWidget {
  const _DialogErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.error_outline,
              color: colorScheme.onErrorContainer,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: colorScheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateTaskDialog extends StatefulWidget {
  const _CreateTaskDialog({
    required this.service,
    required this.topics,
    required this.isFirstTask,
  });

  final TimeTrackingService service;
  final List<Topic> topics;
  final bool isFirstTask;

  @override
  State<_CreateTaskDialog> createState() => _CreateTaskDialogState();
}

class _CreateTaskDialogState extends State<_CreateTaskDialog> {
  static const _ideas = [
    'Eskiz defteri',
    'Kitap okuma',
    'İngilizce',
    'Kodlama',
  ];
  final _nameFocus = FocusNode();
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _newTopicController = TextEditingController();
  final _newTopicFocusNode = FocusNode();

  _TopicMode _topicMode = _TopicMode.none;
  String? _selectedTopicId;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameFocus.dispose();
    _nameController.dispose();
    _newTopicController.dispose();
    _newTopicFocusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _errorMessage = null);

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final created = await widget.service.createTask(
        name: _nameController.text.trim(),
        topicId: _topicMode == _TopicMode.existing ? _selectedTopicId : null,
        newTopicName: _topicMode == _TopicMode.createNew
            ? _newTopicController.text.trim()
            : null,
      );
      if (mounted) {
        Navigator.of(context).pop(created);
      }
    } on TimeTrackingException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _isSubmitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Görev kaydedilemedi. Lütfen tekrar dene.';
          _isSubmitting = false;
        });
      }
    }
  }

  void _setName(String name) {
    _nameController.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    );
    _nameFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    const peach = Color(0xFFFFA469);
    return PopScope(
      canPop: !_isSubmitting,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: _isSubmitting
                      ? null
                      : () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onSurfaceVariant,
                  ),
                  child: const Text('Vazgeç'),
                ),
                TextButton(
                  onPressed: _isSubmitting ? null : _submit,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onSurface,
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text(
                          'Kaydet',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            gradient: RadialGradient(
                              colors: [Color(0x70FFA469), Color(0x00FFA469)],
                            ),
                          ),
                          child: const Icon(Icons.timer_outlined, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  'Yeni görev',
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                'Biriken emeğini takip etmek için ad ver.',
                                style: caption,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Semantics(
                      label: 'Görev adı',
                      child: TextFormField(
                        controller: _nameController,
                        focusNode: _nameFocus,
                        autofocus: true,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w500,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Örn. Eskiz defteri',
                          filled: true,
                          fillColor: colors.surfaceContainerHigh,
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            // Theme primary meets WCAG 3:1 focus contrast;
                            // the pale peach used before did not (~1.7:1).
                            borderSide: BorderSide(
                              color: colors.primary,
                              width: 1.6,
                            ),
                          ),
                          suffixIcon: ValueListenableBuilder(
                            valueListenable: _nameController,
                            builder: (context, value, _) => value.text.isEmpty
                                ? const SizedBox.shrink()
                                : IconButton(
                                    tooltip: 'Temizle',
                                    icon: const Icon(Icons.cancel, size: 19),
                                    onPressed: () => _setName(''),
                                  ),
                          ),
                        ),
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Görev adı boş olamaz.'
                            : null,
                      ),
                    ),
                    if (widget.isFirstTask) ...[
                      const SizedBox(height: 10),
                      Text(localStorageNotice(), style: caption),
                    ],
                    const SizedBox(height: 20),
                    Text('Hızlı fikirler', style: caption),
                    const SizedBox(height: 4),
                    ValueListenableBuilder(
                      valueListenable: _nameController,
                      builder: (context, value, _) => SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final idea in _ideas)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
                                  label: Text(idea),
                                  shape: const StadiumBorder(),
                                  side: BorderSide.none,
                                  showCheckmark: false,
                                  backgroundColor: colors.surfaceContainerHigh,
                                  selectedColor: peach.withValues(alpha: .28),
                                  selected: idea == value.text.trim(),
                                  onSelected: (_) => _setName(idea),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _TopicSelector(
                      topics: widget.topics,
                      mode: _topicMode,
                      selectedTopicId: _selectedTopicId,
                      newTopicController: _newTopicController,
                      newTopicFocusNode: _newTopicFocusNode,
                      onSubmit: _submit,
                      onModeChanged: (mode, topicId) {
                        setState(() {
                          _topicMode = mode;
                          _selectedTopicId = topicId;
                        });
                      },
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 16),
                      _DialogErrorBanner(message: _errorMessage!),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RenameTaskDialog extends StatefulWidget {
  const _RenameTaskDialog({required this.service, required this.task});

  final TimeTrackingService service;
  final TaskItem task;

  @override
  State<_RenameTaskDialog> createState() => _RenameTaskDialogState();
}

class _RenameTaskDialogState extends State<_RenameTaskDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.task.name);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _errorMessage = null);

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await widget.service.renameTask(
        widget.task.id,
        _nameController.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on TimeTrackingException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _isSubmitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Görev adı güncellenemedi.';
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSubmitting,
      child: AlertDialog(
        title: const Text('Ad değiştir'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: _nameController,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Görev adı'),
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submit(),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Görev adı boş olamaz.';
                      }
                      return null;
                    },
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    _DialogErrorBanner(message: _errorMessage!),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSubmitting
                ? null
                : () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Kaydet'),
          ),
        ],
      ),
    );
  }
}

class _RenameTopicDialog extends StatefulWidget {
  const _RenameTopicDialog({required this.service, required this.topic});

  final TimeTrackingService service;
  final Topic topic;

  @override
  State<_RenameTopicDialog> createState() => _RenameTopicDialogState();
}

class _RenameTopicDialogState extends State<_RenameTopicDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.topic.name);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _errorMessage = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);
    try {
      await widget.service.renameTopic(
        widget.topic.id,
        _nameController.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on TimeTrackingException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _isSubmitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Konu adı güncellenemedi.';
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSubmitting,
      child: AlertDialog(
        title: const Text('Konuyu yeniden adlandır'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: _nameController,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Konu adı'),
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submit(),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Konu adı boş olamaz.';
                      }
                      return null;
                    },
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    _DialogErrorBanner(message: _errorMessage!),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSubmitting
                ? null
                : () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Kaydet'),
          ),
        ],
      ),
    );
  }
}

class _ChangeTopicDialog extends StatefulWidget {
  const _ChangeTopicDialog({
    required this.service,
    required this.task,
    required this.topics,
  });

  final TimeTrackingService service;
  final TaskItem task;
  final List<Topic> topics;

  @override
  State<_ChangeTopicDialog> createState() => _ChangeTopicDialogState();
}

class _ChangeTopicDialogState extends State<_ChangeTopicDialog> {
  final _formKey = GlobalKey<FormState>();
  final _newTopicController = TextEditingController();
  final _newTopicFocusNode = FocusNode();

  late _TopicMode _topicMode;
  String? _selectedTopicId;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final existingId = widget.task.topicId;
    if (existingId != null &&
        widget.topics.any((topic) => topic.id == existingId)) {
      _topicMode = _TopicMode.existing;
      _selectedTopicId = existingId;
    } else {
      _topicMode = _TopicMode.none;
      _selectedTopicId = null;
    }
  }

  @override
  void dispose() {
    _newTopicController.dispose();
    _newTopicFocusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _errorMessage = null);

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await widget.service.updateTaskTopic(
        widget.task.id,
        topicId: _topicMode == _TopicMode.existing ? _selectedTopicId : null,
        newTopicName: _topicMode == _TopicMode.createNew
            ? _newTopicController.text.trim()
            : null,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on TimeTrackingException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _isSubmitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Konu güncellenemedi.';
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSubmitting,
      child: AlertDialog(
        title: const Text('Konu değiştir'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _TopicSelector(
                    topics: widget.topics,
                    mode: _topicMode,
                    selectedTopicId: _selectedTopicId,
                    newTopicController: _newTopicController,
                    newTopicFocusNode: _newTopicFocusNode,
                    onSubmit: _submit,
                    onModeChanged: (mode, topicId) {
                      setState(() {
                        _topicMode = mode;
                        _selectedTopicId = topicId;
                      });
                    },
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    _DialogErrorBanner(message: _errorMessage!),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSubmitting
                ? null
                : () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Kaydet'),
          ),
        ],
      ),
    );
  }
}

class _EditSessionDialog extends StatefulWidget {
  const _EditSessionDialog({
    required this.service,
    required this.clock,
    required this.session,
  });

  final TimeTrackingService service;
  final Clock clock;
  final WorkSession session;

  @override
  State<_EditSessionDialog> createState() => _EditSessionDialogState();
}

class _EditSessionDialogState extends State<_EditSessionDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _startDateController;
  late final TextEditingController _startTimeController;
  late final TextEditingController _endDateController;
  late final TextEditingController _endTimeController;

  bool _isSubmitting = false;
  String? _errorMessage;
  Timer? _liveEndTimer;
  bool _endManuallyEdited = false;
  bool _updatingEnd = false;

  @override
  void initState() {
    super.initState();
    final startLocal = widget.session.startedAtUtc.toLocal();
    final endLocal = (widget.session.endedAtUtc ?? widget.clock.nowUtc())
        .toLocal();
    _startDateController = TextEditingController(
      text: formatDateOnly(startLocal),
    );
    _startTimeController = TextEditingController(
      text: formatTimeForInput(startLocal),
    );
    _endDateController = TextEditingController(text: formatDateOnly(endLocal));
    _endTimeController = TextEditingController(
      text: formatTimeForInput(endLocal),
    );
    _endDateController.addListener(_onEndFieldChanged);
    _endTimeController.addListener(_onEndFieldChanged);
    if (widget.session.isRunning) {
      _liveEndTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _tickLiveEnd(),
      );
    }
  }

  void _onEndFieldChanged() {
    if (!_updatingEnd) _endManuallyEdited = true;
  }

  /// Keeps the end field at "now" for a running session while the dialog is
  /// open, until the user edits the end field themselves.
  void _tickLiveEnd() {
    if (!mounted || _endManuallyEdited || _isSubmitting) return;
    final nowLocal = widget.clock.nowUtc().toLocal();
    final dateText = formatDateOnly(nowLocal);
    final timeText = formatTimeForInput(nowLocal);
    if (dateText == _endDateController.text &&
        timeText == _endTimeController.text) {
      return;
    }
    _updatingEnd = true;
    _endDateController.text = dateText;
    _endTimeController.text = timeText;
    _updatingEnd = false;
  }

  @override
  void dispose() {
    _liveEndTimer?.cancel();
    _endDateController.removeListener(_onEndFieldChanged);
    _endTimeController.removeListener(_onEndFieldChanged);
    _startDateController.dispose();
    _startTimeController.dispose();
    _endDateController.dispose();
    _endTimeController.dispose();
    super.dispose();
  }

  Future<void> _pickDate(TextEditingController controller) async {
    final initial =
        parseLocalDate(controller.text) ?? widget.clock.nowUtc().toLocal();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      controller.text = formatDateOnly(picked);
    }
  }

  Future<void> _pickTime(TextEditingController controller) async {
    final parsed = parseLocalTime(controller.text);
    final nowLocal = widget.clock.nowUtc().toLocal();
    final initial = parsed != null
        ? TimeOfDay(hour: parsed.hour, minute: parsed.minute)
        : TimeOfDay(hour: nowLocal.hour, minute: nowLocal.minute);
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null && mounted) {
      // TimeOfDay only edits hours and minutes. Keep the field's seconds.
      controller.text = formatTimeForInput(
        DateTime.utc(
          2000,
          1,
          1,
          picked.hour,
          picked.minute,
          parsed?.second ?? 0,
        ),
      );
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _errorMessage = null);

    if (!_formKey.currentState!.validate()) {
      return;
    }

    final startDate = parseLocalDate(_startDateController.text);
    final startTime = parseLocalTime(_startTimeController.text);
    final endDate = parseLocalDate(_endDateController.text);
    final endTime = parseLocalTime(_endTimeController.text);

    if (startDate == null ||
        startTime == null ||
        endDate == null ||
        endTime == null) {
      return;
    }

    final startedAtUtc = combineLocalDateTimeToUtc(startDate, startTime);
    final endedAtUtc = combineLocalDateTimeToUtc(endDate, endTime);

    setState(() => _isSubmitting = true);
    try {
      await widget.service.updateSession(
        sessionId: widget.session.id,
        startedAtUtc: startedAtUtc,
        endedAtUtc: endedAtUtc,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on TimeTrackingException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _isSubmitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Oturum güncellenemedi. Lütfen tekrar dene.';
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _confirmAndDelete() async {
    if (_isSubmitting) return;
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Oturumu sil'),
        content: const SingleChildScrollView(
          child: Text(
            'Bu oturum kalıcı olarak silinecek ve görev toplamı yeniden hesaplanacak.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            child: const Text('Sil'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });
    try {
      await widget.service.deleteSession(widget.session.id);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on TimeTrackingException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _isSubmitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Oturum silinemedi. Lütfen tekrar dene.';
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_isSubmitting,
      child: AlertDialog(
        title: const Text('Oturumu düzenle'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(16);
                  final stackFields =
                      constraints.maxWidth < 340 || textScale >= 22;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.session.isRunning) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Bu oturum şu an devam ediyor. Bitiş alanı canlı '
                            'ilerliyor; değiştirmezsen kayıt anına kadarki '
                            'süreyle sayacı durdurabilirsin.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      _DateTimeFieldGroup(
                        title: 'Başlangıç',
                        dateLabel: 'Başlangıç tarihi',
                        timeLabel: 'Başlangıç saati',
                        datePickerTooltip: 'Başlangıç tarihi seç',
                        timePickerTooltip: 'Başlangıç saati seç',
                        dateController: _startDateController,
                        timeController: _startTimeController,
                        stackVertically: stackFields,
                        onPickDate: () => _pickDate(_startDateController),
                        onPickTime: () => _pickTime(_startTimeController),
                      ),
                      const SizedBox(height: 16),
                      _DateTimeFieldGroup(
                        title: 'Bitiş',
                        dateLabel: 'Bitiş tarihi',
                        timeLabel: 'Bitiş saati',
                        datePickerTooltip: 'Bitiş tarihi seç',
                        timePickerTooltip: 'Bitiş saati seç',
                        dateController: _endDateController,
                        timeController: _endTimeController,
                        stackVertically: stackFields,
                        onPickDate: () => _pickDate(_endDateController),
                        onPickTime: () => _pickTime(_endTimeController),
                      ),
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 16),
                        _DialogErrorBanner(message: _errorMessage!),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSubmitting ? null : _confirmAndDelete,
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            child: const Text('Oturumu sil'),
          ),
          TextButton(
            onPressed: _isSubmitting
                ? null
                : () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Kaydet'),
          ),
        ],
      ),
    );
  }
}

class _DateTimeFieldGroup extends StatelessWidget {
  const _DateTimeFieldGroup({
    required this.title,
    required this.dateLabel,
    required this.timeLabel,
    required this.datePickerTooltip,
    required this.timePickerTooltip,
    required this.dateController,
    required this.timeController,
    required this.stackVertically,
    required this.onPickDate,
    required this.onPickTime,
  });

  final String title;
  final String dateLabel;
  final String timeLabel;
  final String datePickerTooltip;
  final String timePickerTooltip;
  final TextEditingController dateController;
  final TextEditingController timeController;
  final bool stackVertically;
  final VoidCallback onPickDate;
  final VoidCallback onPickTime;

  @override
  Widget build(BuildContext context) {
    final dateField = TextFormField(
      controller: dateController,
      decoration: InputDecoration(
        labelText: dateLabel,
        hintText: 'GG.AA.YYYY',
        suffixIcon: IconButton(
          icon: const Icon(Icons.calendar_today_outlined),
          tooltip: datePickerTooltip,
          onPressed: onPickDate,
        ),
      ),
      keyboardType: TextInputType.datetime,
      validator: (value) {
        if (value == null || parseLocalDate(value) == null) {
          return 'Geçerli bir tarih girin (GG.AA.YYYY).';
        }
        return null;
      },
    );

    final timeField = TextFormField(
      controller: timeController,
      decoration: InputDecoration(
        labelText: timeLabel,
        hintText: 'SS:DD',
        suffixIcon: IconButton(
          icon: const Icon(Icons.schedule),
          tooltip: timePickerTooltip,
          onPressed: onPickTime,
        ),
      ),
      keyboardType: TextInputType.datetime,
      validator: (value) {
        if (value == null || parseLocalTime(value) == null) {
          return 'Geçerli bir saat girin (SS:DD veya SS:DD:SN).';
        }
        return null;
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        if (stackVertically) ...[
          dateField,
          const SizedBox(height: 12),
          timeField,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: dateField),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: timeField),
            ],
          ),
      ],
    );
  }
}
