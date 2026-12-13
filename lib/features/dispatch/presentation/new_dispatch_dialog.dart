import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../auth/domain/app_user.dart';
import '../data/dispatch_service.dart';
import '../domain/dispatch.dart';

class NewDispatchDialog extends StatefulWidget {
  const NewDispatchDialog({
    super.key,
    required this.service,
    required this.actor,
  });

  final DispatchService service;
  final AppUser actor;

  @override
  State<NewDispatchDialog> createState() => _NewDispatchDialogState();
}

class _NewDispatchDialogState extends State<NewDispatchDialog> {
  final _formKey = GlobalKey<FormState>();
  final _patient = TextEditingController();
  final _item = TextEditingController();
  final _pharmacy = TextEditingController();
  final _destination = TextEditingController();
  final _notes = TextEditingController();

  DispatchPriority _priority = DispatchPriority.routine;
  bool _coldChain = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _patient.dispose();
    _item.dispose();
    _pharmacy.dispose();
    _destination.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save({required bool submit}) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.create(
        actor: widget.actor,
        patientName: _patient.text,
        pharmacyLocation: _pharmacy.text,
        destination: _destination.text,
        item: _item.text,
        priority: _priority,
        coldChain: _coldChain,
        notes: _notes.text,
        submit: submit,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  Widget _field(
    String label,
    TextEditingController c,
    int max, {
    int lines = 1,
    bool required = true,
  }) {
    return TextFormField(
      controller: c,
      enabled: !_busy,
      minLines: lines,
      maxLines: lines,
      textCapitalization: TextCapitalization.sentences,
      inputFormatters: [LengthLimitingTextInputFormatter(max)],
      decoration: InputDecoration(
        labelText: required ? label : '$label (optional)',
      ),
      validator: required
          ? (v) => (v == null || v.trim().isEmpty) ? 'Required' : null
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('New dispatch'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SizedBox(
          width: double.maxFinite,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _field('Patient name', _patient, 120),
                  const SizedBox(height: 14),
                  _field('Medication or supplies', _item, 300),
                  const SizedBox(height: 14),
                  _field('Pharmacy location', _pharmacy, 120),
                  const SizedBox(height: 14),
                  _field('Delivery address', _destination, 300),
                  const SizedBox(height: 16),
                  SegmentedButton<DispatchPriority>(
                    segments: [
                      for (final p in DispatchPriority.values)
                        ButtonSegment(value: p, label: Text(p.label)),
                    ],
                    selected: {_priority},
                    onSelectionChanged: _busy
                        ? null
                        : (s) => setState(() => _priority = s.first),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Cold chain required'),
                    subtitle: const Text(
                      'Needs temperature-controlled transport',
                    ),
                    value: _coldChain,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _coldChain = v),
                  ),
                  const SizedBox(height: 8),
                  _field('Notes', _notes, 1000, lines: 3, required: false),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: scheme.error)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          onPressed: _busy ? null : () => _save(submit: false),
          child: const Text('Save draft'),
        ),
        FilledButton(
          onPressed: _busy ? null : () => _save(submit: true),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Submit for pickup'),
        ),
      ],
    );
  }
}
