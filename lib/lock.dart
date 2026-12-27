import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'config.dart' show bridge;

Future<bool> unlock(
  BuildContext context, {
  required bool exists,
  bool change = false,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (_) => _Lock(exists, change),
      ) ??
      false;
}

class _Lock extends StatefulWidget {
  const _Lock(this.exists, this.change);
  final bool exists, change;
  @override
  State<_Lock> createState() => _LockState();
}

class _LockState extends State<_Lock> {
  final old = TextEditingController(),
      next = TextEditingController(),
      confirm = TextEditingController();
  bool pending = false;
  String? error;
  bool get setting => widget.change || !widget.exists;
  @override
  void dispose() {
    old.dispose();
    next.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (pending) return;
    if (widget.exists && old.text.length < 4 ||
        setting && next.text.length < 4) {
      setState(() => error = 'Use 4 to 8 digits');
      return;
    }
    if (setting && next.text != confirm.text) {
      setState(() => error = 'New PINs do not match');
      return;
    }
    setState(() => pending = true);
    try {
      final msg = await bridge.invokeMethod<String>('pin', {
        'old': widget.exists ? old.text : null,
        'next': setting ? next.text : null,
      });
      if (!mounted) return;
      if (msg == '') {
        Navigator.pop(context, true);
        return;
      }
      setState(() {
        pending = false;
        error = msg ?? 'PIN unavailable';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          pending = false;
          error = 'Could not access the device key';
        });
      }
    }
  }

  Widget field(String label, TextEditingController ctrl, bool last) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(
      controller: ctrl,
      autofocus: ctrl == (widget.exists ? old : next),
      keyboardType: TextInputType.number,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(8),
      ],
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onSubmitted: last ? (_) => submit() : null,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: const Icon(Icons.lock_outline_rounded),
    title: Text(
      widget.change
          ? 'Change PIN'
          : widget.exists
          ? 'Unlock settings'
          : 'Create settings PIN',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (setting)
            const Text('Use 4 to 8 digits. Keep your PIN somewhere safe.'),
          if (widget.exists)
            field(setting ? 'Current PIN' : 'PIN', old, !setting),
          if (setting) ...[
            field('New PIN', next, false),
            field('Confirm PIN', confirm, true),
          ],
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: pending ? null : submit,
        child: Text(setting ? 'Save PIN' : 'Unlock'),
      ),
    ],
  );
}
