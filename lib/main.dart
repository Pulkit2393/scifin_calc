import 'package:flutter/material.dart';

import 'storage/app_storage.dart';
import 'ui/app_shell.dart';
import 'ui/theme.dart';

void main() {
  runApp(const SciFinApp());
}

/// Root app: owns local storage and the Matte Dark / Crisp Daylight
/// theme toggle, and hosts the calculator shell. Fully offline.
class SciFinApp extends StatefulWidget {
  const SciFinApp({super.key});

  @override
  State<SciFinApp> createState() => _SciFinAppState();
}

class _SciFinAppState extends State<SciFinApp> {
  final AppStorage _storage = AppStorage();
  bool _dark = true;

  @override
  void initState() {
    super.initState();
    _storage.init().then((_) {
      if (!mounted) return;
      final theme = _storage.settings['theme'];
      if (theme is bool) setState(() => _dark = theme);
    });
  }

  Future<void> _onDarkChanged(bool dark) async {
    setState(() => _dark = dark);
    _storage.settings['theme'] = dark;
    await _storage.saveSettings();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SciFin Calc',
      debugShowCheckedModeBanner: false,
      theme: buildCrispDaylight(),
      darkTheme: buildMatteDark(),
      themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
      home: SciFinShell(
        storage: _storage,
        dark: _dark,
        onDarkChanged: _onDarkChanged,
      ),
    );
  }
}
