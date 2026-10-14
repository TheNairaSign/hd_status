import 'package:flutter/material.dart';

import '../services/backend.dart';
import '../theme/app_theme.dart';
import 'hd_widgets.dart';
import 'primary_button.dart';

/// Debug-build stand-in for "press Send in WhatsApp": asks for the user's
/// WhatsApp number (remembered after the first time) and hands it to
/// [onConnect], which calls POST /dev/inbound. The dev backend has no Meta
/// webhook, so this is the only way to link there.
class DevConnectPanel extends StatefulWidget {
  const DevConnectPanel({super.key, required this.onConnect, required this.label});

  final Future<void> Function(String phone) onConnect;
  final String label;

  @override
  State<DevConnectPanel> createState() => _DevConnectPanelState();
}

class _DevConnectPanelState extends State<DevConnectPanel> {
  final _controller = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    HdBackend.instance.devPhone().then((p) {
      if (p != null && mounted && _controller.text.isEmpty) _controller.text = p;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// "+234 802 123 4567" / "2348021234567" → "+2348021234567".
  String? _normalize(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 8 || digits.length > 15) return null;
    return '+$digits';
  }

  Future<void> _submit() async {
    final phone = _normalize(_controller.text);
    if (phone == null) {
      setState(() => _error = 'Enter your full WhatsApp number with country code, e.g. +234 802 123 4567');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await widget.onConnect(phone);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Eyebrow('Dev backend · no WhatsApp webhook'),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          controller: _controller,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: 'Your WhatsApp number',
            hintText: '+234 802 123 4567',
            errorText: _error,
            errorMaxLines: 2,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        PrimaryButton(label: _busy ? 'Connecting…' : widget.label, onPressed: _busy ? null : _submit),
      ],
    );
  }
}
