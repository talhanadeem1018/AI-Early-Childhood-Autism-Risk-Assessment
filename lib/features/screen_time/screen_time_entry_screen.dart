import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../models/screen_time_model.dart';
import '../../providers/app_state_provider.dart';

class ScreenTimeEntryScreen extends StatefulWidget {
  const ScreenTimeEntryScreen({
    super.key,
    required this.child,
    this.existing,
    this.state,
  });

  final ChildProfile child;
  final ScreenTimeEntry? existing;
  final AppStateProvider? state;

  @override
  State<ScreenTimeEntryScreen> createState() => _ScreenTimeEntryScreenState();
}

class _ScreenTimeEntryScreenState extends State<ScreenTimeEntryScreen> {
  static const _uuid = Uuid();
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _minutesController;
  late final TextEditingController _sessionsController;
  late final TextEditingController _notesController;

  late DateTime _date;
  late String _category;
  late String _device;
  late bool _supervised;
  late Set<String> _selectedTags;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _minutesController = TextEditingController(
      text: e != null ? e.durationMinutes.toString() : '',
    );
    _sessionsController = TextEditingController(
      text: (e?.sessionCount ?? 1).toString(),
    );
    _notesController = TextEditingController(text: e?.notes ?? '');
    _date = e?.entryDate ?? DateUtils.dateOnly(DateTime.now());
    _category = e?.category ?? 'educational';
    _device = e?.device ?? 'tablet';
    _supervised = e?.supervised ?? true;
    _selectedTags = Set<String>.from(e?.behaviorTags ?? const []);
  }

  @override
  void dispose() {
    _minutesController.dispose();
    _sessionsController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(today.year - 2),
      lastDate: today,
    );
    if (picked != null) {
      setState(() => _date = DateUtils.dateOnly(picked));
    }
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final provider = widget.state ?? AppStateProvider.instance;
    final mins = int.parse(_minutesController.text.trim());
    final sessions = int.parse(_sessionsController.text.trim());

    try {
      final entry = ScreenTimeEntry(
        id: widget.existing?.id ?? _uuid.v4(),
        childId: widget.child.id,
        entryDate: _date,
        durationMinutes: mins,
        category: _category,
        sessionCount: sessions,
        device: _device,
        supervised: _supervised,
        behaviorTags: _selectedTags.toList(),
        notes: _notesController.text.trim(),
      );

      if (widget.existing == null) {
        await provider.addScreenTimeEntry(entry);
      } else {
        await provider.updateScreenTimeEntry(entry);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.state ?? AppStateProvider.instance;
    final tags = provider.behaviorTags;

    return AppShellScaffold(
      title: widget.existing == null ? 'Log Screen Time' : 'Edit Screen Time',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const DisclaimerBanner(text: Disclaimers.screenTime),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: _pickDate,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Date *',
                              prefixIcon: Icon(Icons.calendar_today_rounded),
                            ),
                            child: Text(
                              '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          key: const Key('st-minutes'),
                          controller: _minutesController,
                          keyboardType: TextInputType.number,
                          validator: Validators.screenTimeMinutes,
                          decoration: const InputDecoration(
                            labelText: 'Duration (minutes) *',
                            prefixIcon: Icon(Icons.timer_outlined),
                            hintText: 'e.g. 30',
                          ),
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          initialValue: _category,
                          decoration: const InputDecoration(
                            labelText: 'Content Category *',
                            prefixIcon: Icon(Icons.category_outlined),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'educational',
                              child: Text('Educational'),
                            ),
                            DropdownMenuItem(
                              value: 'entertainment',
                              child: Text('Entertainment'),
                            ),
                            DropdownMenuItem(
                              value: 'gaming_video',
                              child: Text('Gaming / Video'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _category = v);
                          },
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _sessionsController,
                                keyboardType: TextInputType.number,
                                validator: Validators.sessionCount,
                                decoration: const InputDecoration(
                                  labelText: 'Sessions',
                                  prefixIcon: Icon(Icons.repeat_rounded),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _device,
                                decoration: const InputDecoration(
                                  labelText: 'Device',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'tablet',
                                    child: Text('Tablet'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'tv',
                                    child: Text('TV'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'phone',
                                    child: Text('Phone'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'other',
                                    child: Text('Other'),
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _device = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _supervised,
                          activeThumbColor: AppTheme.primaryTeal,
                          title: const Text('Caregiver co-viewed / supervised'),
                          onChanged: (v) => setState(() => _supervised = v),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Daily Behavior Observations',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: tags.map((tag) {
                            final active = _selectedTags.contains(tag);
                            return FilterChip(
                              selected: active,
                              selectedColor: AppTheme.mintSurface,
                              label: Text(
                                tag.replaceAll('_', ' '),
                                style: const TextStyle(fontSize: 12),
                              ),
                              onSelected: (v) {
                                setState(() {
                                  if (v) {
                                    _selectedTags.add(tag);
                                  } else {
                                    _selectedTags.remove(tag);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _notesController,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Optional Parent Notes',
                            prefixIcon: Icon(Icons.note_alt_outlined),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: const TextStyle(color: AppTheme.highColor),
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton(
                          key: const Key('st-save'),
                          onPressed: _saving ? null : _save,
                          child: _saving
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Save Screen-Time Entry'),
                        ),
                      ],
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
