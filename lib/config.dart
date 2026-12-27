import 'dart:convert';

import 'lock.dart';
import 'updates.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const bridge = MethodChannel('rotech');
const colors = [Color(0xff47f3d0), Color(0xffab9bff), Color(0xffffb957)];
const bg = Color(0xff091019),
    panel = Color(0xff152230),
    muted = Color(0xffa2b5c8);
const actions = [
  'Forward',
  'Backward',
  'Turn left',
  'Turn right',
  'L up',
  'L down',
  'R up',
  'R down',
  'Head left',
  'Head right',
];
const codes = 'FBLRUDIJ<>';

class Config {
  int icon = 0, speed = 50;
  bool auto = true, haptic = true;
  String version = '1.1.0';
  bool locked = false;
  Uint8List? photo;
  List<String> mapping = codes.split('');
  String describe(int i) {
    final index = codes.indexOf(mapping[i]);
    return index < 0 ? '${actions[i]} • ${mapping[i]}' : actions[index];
  }

  Future<void> load() async {
    final data = await bridge.invokeMapMethod<String, dynamic>('load');
    locked = data?['locked'] ?? false;
    photo = data?['photo'];
    version = data?['version'] ?? version;
    if (data?['config'] == null) return;
    final j = jsonDecode(data!['config']);
    icon = j['icon'];
    speed = j['speed'];
    auto = j['auto'];

    haptic = j['haptic'];
    mapping = [
      for (final entry in j['mapping'])
        entry is int ? codes[entry] : entry as String,
    ];
  }

  Future<void> save() => bridge.invokeMethod(
    'save',
    jsonEncode({
      'icon': icon,
      'speed': speed,
      'auto': auto,
      'haptic': haptic,

      'mapping': mapping,
    }),
  );
}

class Settings extends StatefulWidget {
  const Settings(this.c, this.change, this.check, {super.key});
  final Config c;
  final VoidCallback change;
  final Future<void> Function(BuildContext) check;
  @override
  State<Settings> createState() => _SettingsState();
}

class _SettingsState extends State<Settings> {
  Config get c => widget.c;
  late final inputs = [
    for (final key in c.mapping) TextEditingController(text: key),
  ];
  bool checking = false;
  @override
  void dispose() {
    for (final input in inputs) {
      input.dispose();
    }
    super.dispose();
  }

  void note(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> picture(String method) async {
    try {
      final result = await bridge.invokeMethod(method);
      if (!mounted) return;
      if (method == 'shortcut') {
        note(
          result == true
              ? 'Shortcut requested'
              : 'This launcher does not support pinning',
        );
      } else if (result != null || method == 'clear') {
        update(() => c.photo = result);
      }
    } catch (_) {
      if (mounted) note('Could not apply this image');
    }
  }

  void update(VoidCallback edit) {
    setState(edit);
    widget.change();
    c.save();
  }

  Widget title(String s) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 12),
    child: Text(
      s,
      style: TextStyle(
        color: colors[c.icon],
        fontWeight: FontWeight.bold,
        letterSpacing: 1.6,
        fontSize: 12,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 36),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline),
              title: const Text('Change settings PIN'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unlock(context, exists: true, change: true),
            ),
            title('APP ICON & ACCENT'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: c.photo == null
                  ? const Icon(Icons.photo_outlined)
                  : CircleAvatar(backgroundImage: MemoryImage(c.photo!)),
              title: const Text('Choose from gallery'),
              subtitle: const Text('Dashboard and home-screen shortcut'),
              onTap: () => picture('pick'),
            ),
            if (c.photo != null)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => picture('shortcut'),
                      child: const Text('Pin to home screen'),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove photo',
                    onPressed: () => picture('clear'),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            const Text('App drawer icon'),
            Row(
              children: [
                for (int i = 0; i < 3; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(
                            color: i == c.icon ? colors[i] : panel,
                            width: 2,
                          ),
                          backgroundColor: panel,
                          padding: const EdgeInsets.all(14),
                        ),
                        onPressed: () async {
                          await bridge.invokeMethod('icon', i);
                          if (mounted) update(() => c.icon = i);
                        },
                        child: Icon(
                          Icons.smart_toy_rounded,
                          color: colors[i],
                          size: 34,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const Text(
              'Your launcher may take a moment to refresh.',
              style: TextStyle(color: muted),
            ),
            title('BUTTON RESPONSE'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Touch feedback'),
              value: c.haptic,
              onChanged: (v) => update(() => c.haptic = v),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Button assignments'),
              subtitle: const Text(
                'Type one character per button. S is reserved for STOP.',
              ),
              children: [
                for (int i = 0; i < 10; i++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(actions[i]),
                    subtitle: Text('Default  ${codes[i]}'),
                    trailing: SizedBox(
                      width: 76,
                      child: TextField(
                        controller: inputs[i],
                        textAlign: TextAlign.center,
                        autocorrect: false,
                        enableSuggestions: false,
                        onTap: () => inputs[i].selection = TextSelection(
                          baseOffset: 0,
                          extentOffset: inputs[i].text.length,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[!-RT-~]'),
                          ),
                          LengthLimitingTextInputFormatter(1),
                        ],
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) {
                          if (v.isNotEmpty) update(() => c.mapping[i] = v);
                        },
                        onEditingComplete: () {
                          if (inputs[i].text.isEmpty) {
                            inputs[i].text = c.mapping[i];
                          }
                          FocusScope.of(context).unfocus();
                        },
                        onTapOutside: (_) {
                          if (inputs[i].text.isEmpty) {
                            inputs[i].text = c.mapping[i];
                          }
                        },
                      ),
                    ),
                  ),
                TextButton(
                  onPressed: () => update(() {
                    c.mapping = codes.split('');
                    for (int i = 0; i < 10; i++) {
                      inputs[i].text = codes[i];
                    }
                  }),
                  child: const Text('Restore defaults'),
                ),
              ],
            ),
            title('SOFTWARE UPDATES'),
            Text('Rotech • v${c.version}'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Check on startup'),
              value: c.auto,
              onChanged: (v) => update(() => c.auto = v),
            ),
            FilledButton.tonal(
              onPressed: checking
                  ? null
                  : () async {
                      setState(() => checking = true);
                      await widget.check(context);
                      if (mounted) setState(() => checking = false);
                    },
              child: Text(checking ? 'Checking…' : 'Check for updates'),
            ),
            const SizedBox(height: 24),
            const RobotUpdate(),
          ],
        ),
      ),
    );
  }
}
