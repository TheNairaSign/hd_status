import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api_client.dart';
import '../api/api_models.dart';
import '../services/backend.dart';
import '../services/storage_check_service.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/primary_button.dart';

/// Bug report / feedback (spec §8). The admin panel defines the fields;
/// this renders whatever comes back, uploads up to 3 screenshots the same
/// way as media, and adds flat diagnostics.
class FormScreen extends StatefulWidget {
  const FormScreen({super.key, required this.formKey});

  final String formKey;

  @override
  State<FormScreen> createState() => _FormScreenState();
}

class _FormScreenState extends State<FormScreen> {
  static const _maxAttachments = 3;

  final _api = HdBackend.instance.api;
  final _formState = GlobalKey<FormState>();
  late Future<FormDef> _def = _api.form(widget.formKey);
  final Map<String, Object?> _answers = {};
  final List<XFile> _shots = [];
  bool _submitting = false;

  Future<void> _addScreenshots() async {
    final picked = await ImagePicker().pickMultiImage(limit: _maxAttachments - _shots.length);
    if (!mounted) return;
    setState(() => _shots.addAll(picked.take(_maxAttachments - _shots.length)));
  }

  Future<void> _submit(FormDef def) async {
    if (!(_formState.currentState?.validate() ?? false)) return;
    _formState.currentState!.save();
    setState(() => _submitting = true);
    try {
      final keys = <String>[];
      for (final shot in _shots) {
        final file = File(shot.path);
        final type = shot.path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
        final ticket = await _api.attachmentUploadUrl(contentType: type, sizeBytes: await file.length());
        await _api.upload(ticket, file);
        keys.add(ticket.objectKey);
      }
      final freeMb = await StorageCheckService().freeBytes().then((b) => b ~/ (1024 * 1024)).catchError((_) => -1);
      await _api.submitForm(
        def.key,
        answers: compactAnswers(_answers),
        attachments: keys,
        diagnostics: {
          'locale': ui.PlatformDispatcher.instance.locale.toLanguageTag(),
          if (freeMb >= 0) 'freeStorageMb': freeMb,
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Thanks. We got it.')));
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<FormDef>(
      future: _def,
      builder: (context, snap) {
        final def = snap.data;
        return Scaffold(
          appBar: HdTitleBar(title: def?.title ?? ''),
          body: snap.hasError
              ? Center(
                  child: TextButton(
                    onPressed: () => setState(() => _def = _api.form(widget.formKey)),
                    child: const Text("Couldn't load the form. Try again"),
                  ),
                )
              : def == null
                  ? const Center(child: CircularProgressIndicator())
                  : Form(
                      key: _formState,
                      child: ListView(
                        padding: const EdgeInsets.all(AppSpacing.screenPadding),
                        children: [
                          if (def.description != null) ...[
                            Text(def.description!, style: TextStyle(color: context.appPalette.secondaryText)),
                            const SizedBox(height: AppSpacing.lg),
                          ],
                          for (final field in def.fields) ...[
                            _field(field),
                            const SizedBox(height: AppSpacing.lg),
                          ],
                          if (def.allowAttachments) ...[
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.sm,
                              children: [
                                for (final shot in _shots)
                                  Stack(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.file(File(shot.path), width: 72, height: 72, fit: BoxFit.cover),
                                      ),
                                      Positioned(
                                        right: 0,
                                        top: 0,
                                        child: GestureDetector(
                                          onTap: () => setState(() => _shots.remove(shot)),
                                          child: const CircleAvatar(radius: 10, child: Icon(Icons.close, size: 12)),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                            if (_shots.length < _maxAttachments)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: _addScreenshots,
                                  icon: const Icon(Icons.add_photo_alternate_outlined),
                                  label: const Text('Add screenshots'),
                                ),
                              ),
                            const SizedBox(height: AppSpacing.lg),
                          ],
                          PrimaryButton(
                            label: _submitting ? 'Sending…' : 'Send',
                            onPressed: _submitting ? null : () => _submit(def),
                          ),
                        ],
                      ),
                    ),
        );
      },
    );
  }

  Widget _field(FormFieldDef f) {
    String? requiredText(String? v) => f.required && (v == null || v.trim().isEmpty) ? 'Required' : null;
    final label = f.label;

    switch (f.type) {
      case FormFieldType.text:
      case FormFieldType.textarea:
      case FormFieldType.email:
        return TextFormField(
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
          maxLength: f.maxLength,
          minLines: f.type == FormFieldType.textarea ? 4 : 1,
          maxLines: f.type == FormFieldType.textarea ? 8 : 1,
          keyboardType: f.type == FormFieldType.email ? TextInputType.emailAddress : TextInputType.text,
          validator: (v) {
            final req = requiredText(v);
            if (req != null) return req;
            if (f.type == FormFieldType.email && v != null && v.isNotEmpty && !v.contains('@')) {
              return 'Enter a valid email';
            }
            return null;
          },
          onSaved: (v) => _answers[f.id] = (v ?? '').trim().isEmpty ? null : v!.trim(),
        );
      case FormFieldType.select:
        return DropdownButtonFormField<String>(
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
          items: [for (final o in f.options) DropdownMenuItem(value: o, child: Text(o))],
          onChanged: (_) {},
          validator: (v) => f.required && v == null ? 'Required' : null,
          onSaved: (v) => _answers[f.id] = v,
        );
      case FormFieldType.rating:
        return FormField<int>(
          validator: (v) => f.required && v == null ? 'Required' : null,
          onSaved: (v) => _answers[f.id] = v,
          builder: (state) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label),
              Row(
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      tooltip: '$i of 5',
                      isSelected: (state.value ?? 0) >= i,
                      onPressed: () => state.didChange(i),
                      icon: Icon((state.value ?? 0) >= i ? Icons.star_rounded : Icons.star_outline_rounded),
                      color: Theme.of(context).colorScheme.primary,
                    ),
                ],
              ),
              if (state.hasError)
                Text(state.errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
            ],
          ),
        );
      case FormFieldType.checkbox:
        return FormField<bool>(
          initialValue: false,
          onSaved: (v) => _answers[f.id] = v ?? false,
          builder: (state) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(label),
            value: state.value ?? false,
            onChanged: state.didChange,
          ),
        );
    }
  }
}

/// The answers to send: unanswered optional fields are left out instead of
/// being sent as null. The server checks a present field against its type
/// ("Invalid input: expected string, received null") and only accepts a
/// missing one; empty or whitespace-only text counts as unanswered.
Map<String, Object?> compactAnswers(Map<String, Object?> answers) => {
      for (final e in answers.entries)
        if (e.value != null && !(e.value is String && (e.value as String).trim().isEmpty)) e.key: e.value,
    };
