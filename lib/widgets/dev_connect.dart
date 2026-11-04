import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../hd/phone_number.dart';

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

  /// The phone's region (e.g. NG), used to complete a number typed in local
  /// form like 0803 123 4567.
  final String? _region = ui.PlatformDispatcher.instance.locale.countryCode;

  Future<void> _submit() async {
    final phone = toE164(_controller.text, region: _region);
    if (phone == null) {
      setState(() => _error = 'Enter your WhatsApp number with its country code, e.g. +234 803 123 4567');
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
            helperText: kCallingCodes[_region?.toUpperCase()] == null
                ? 'Include your country code, e.g. +234'
                : 'Numbers starting with 0 get +${kCallingCodes[_region!.toUpperCase()]} added',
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
