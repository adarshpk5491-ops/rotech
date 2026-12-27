import 'dart:convert';
import 'dart:io';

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
const repoKey = String.fromEnvironment(
  'GITHUB_REPO',
  defaultValue: 'adarshpk5491-ops/rotech',
);
bool validRepo(String s) =>
    RegExp(r'^[a-zA-Z0-9_-]+/[a-zA-Z0-9_-][a-zA-Z0-9_.-]*$').hasMatch(s);
bool newer(String tag, String installed) {
  List<int>? parts(String s) {
    if (!RegExp(r'^v?\d+\.\d+\.\d+$').hasMatch(s)) return null;
    return s.replaceFirst('v', '').split('.').map(int.parse).toList();
  }

  final a = parts(tag), b = parts(installed);
  if (a == null || b == null) return false;
  for (int i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

Future<String> latest(String repo) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(
      Uri.https('api.github.com', '/repos/$repo/releases/latest'),
    );
    req.headers.set('User-Agent', 'Rotech-Android');
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw HttpException('GitHub returned ${res.statusCode}');
    }
    return jsonDecode(
          await res
              .transform(utf8.decoder)
              .join()
              .timeout(const Duration(seconds: 10)),
        )['tag_name']
        as String;
  } finally {
    client.close(force: true);
  }
}

class Config {
  int icon = 0, speed = 50;
  bool auto = true, haptic = true;
  String repo = repoKey, version = '1.0.0';
  List<int> mapping = List.generate(10, (i) => i);
  Future<void> load() async {
    final data = await bridge.invokeMapMethod<String, dynamic>('load');
    version = data?['version'] ?? version;
    if (data?['config'] == null) return;
    final j = jsonDecode(data!['config']);
    icon = j['icon'];
    speed = j['speed'];
    auto = j['auto'];
    repo = j['repo'];
    haptic = j['haptic'];
    mapping = List<int>.from(j['mapping']);
  }

  Future<void> save() => bridge.invokeMethod(
    'save',
    jsonEncode({
      'icon': icon,
      'speed': speed,
      'auto': auto,
      'haptic': haptic,
      'repo': repo,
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
  late final repo = TextEditingController(text: c.repo);
  bool checking = false;
  @override
  void dispose() {
    repo.dispose();
    super.dispose();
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
    final ok = validRepo(repo.text.trim());
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 36),
          children: [
            title('APP ICON & ACCENT'),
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
              subtitle: const Text('Choose the action sent while held'),
              children: [
                for (int i = 0; i < 10; i++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(actions[i]),
                    trailing: DropdownButton<int>(
                      value: c.mapping[i],
                      items: [
                        for (int j = 0; j < 10; j++)
                          DropdownMenuItem(value: j, child: Text(actions[j])),
                      ],
                      onChanged: (v) => update(() => c.mapping[i] = v!),
                    ),
                  ),
                TextButton(
                  onPressed: () =>
                      update(() => c.mapping = List.generate(10, (i) => i)),
                  child: const Text('Restore defaults'),
                ),
              ],
            ),
            title('SOFTWARE UPDATES'),
            Text('Rotech  •  v${c.version}'),
            const SizedBox(height: 16),
            TextField(
              controller: repo,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'GitHub repository',
                hintText: 'owner/repository',
                border: const OutlineInputBorder(),
                errorText: ok || repo.text.isEmpty
                    ? null
                    : 'Enter owner/repository',
              ),
              onChanged: (v) => update(() => c.repo = v.trim()),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Check on startup'),
              value: c.auto,
              onChanged: (v) => update(() => c.auto = v),
            ),
            FilledButton.tonal(
              onPressed: !ok || checking
                  ? null
                  : () async {
                      setState(() => checking = true);
                      await widget.check(context);
                      if (mounted) setState(() => checking = false);
                    },
              child: Text(checking ? 'Checking…' : 'Check for updates'),
            ),
          ],
        ),
      ),
    );
  }
}
