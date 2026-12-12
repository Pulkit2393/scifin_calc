import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One timestamped entry on the history tape (CALC_PRO_SPEC.md §1.1).
class HistoryEntry {
  const HistoryEntry({
    required this.expression,
    required this.result,
    required this.timestamp,
  });

  HistoryEntry.now(this.expression, this.result)
      : timestamp = DateTime.now();

  final String expression;
  final String result;
  final DateTime timestamp;

  Map<String, dynamic> toJson() => {
        'expression': expression,
        'result': result,
        'timestamp': timestamp.toIso8601String(),
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> json) => HistoryEntry(
        expression: json['expression'] as String? ?? '',
        result: json['result'] as String? ?? '',
        timestamp:
            DateTime.tryParse(json['timestamp'] as String? ?? '') ??
                DateTime.now(),
      );
}

/// A named JSON snapshot of calculator/finance state (§1.1/§4.1).
class SavedScenario {
  const SavedScenario({
    required this.name,
    required this.mode,
    required this.data,
    required this.savedAt,
  });

  final String name;
  final String mode;
  final Map<String, dynamic> data;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => {
        'name': name,
        'mode': mode,
        'data': data,
        'savedAt': savedAt.toIso8601String(),
      };

  factory SavedScenario.fromJson(Map<String, dynamic> json) => SavedScenario(
        name: json['name'] as String? ?? 'Scenario',
        mode: json['mode'] as String? ?? 'scientific',
        data: (json['data'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{},
        savedAt:
            DateTime.tryParse(json['savedAt'] as String? ?? '') ??
                DateTime.now(),
      );
}

/// Local JSON persistence (history, scenarios, settings, memory).
/// Falls back to in-memory storage when a documents directory is
/// unavailable (unit tests, restricted sandboxes). Zero network use.
class AppStorage {
  AppStorage();

  File? _file;
  bool _inMemory = false;

  final List<HistoryEntry> history = [];
  final Map<String, SavedScenario> scenarios = {};
  final Map<String, dynamic> settings = {};
  final Map<String, double> memory = {
    'M1': 0, 'M2': 0, 'M3': 0, 'M4': 0,
  };

  Future<void> init() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final sciDir = Directory(p.join(dir.path, 'scifin_calc'));
      await sciDir.create(recursive: true);
      _file = File(p.join(sciDir.path, 'scifin_state.json'));
      if (await _file!.exists()) {
        final raw = await _file!.readAsString();
        _apply(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {
      _inMemory = true;
    }
  }

  bool get isInMemory => _inMemory;

  void _apply(Map<String, dynamic> json) {
    final h = json['history'];
    if (h is List) {
      history
        ..clear()
        ..addAll(h
            .whereType<Map>()
            .map((e) => HistoryEntry.fromJson(e.cast<String, dynamic>())));
    }
    final s = json['scenarios'];
    if (s is Map) {
      scenarios.clear();
      for (final entry in s.entries) {
        if (entry.value is Map) {
          final sc =
              SavedScenario.fromJson(entry.value.cast<String, dynamic>());
          scenarios[entry.key.toString()] = sc;
        }
      }
    }
    final st = json['settings'];
    if (st is Map) settings.addAll(st.cast<String, dynamic>());
    final mem = json['memory'];
    if (mem is Map) {
      for (final e in mem.entries) {
        if (e.value is num) {
          memory[e.key.toString()] = (e.value as num).toDouble();
        }
      }
    }
  }

  Map<String, dynamic> _snapshot() => {
        'history': [for (final h in history) h.toJson()],
        'scenarios': {
          for (final e in scenarios.entries) e.key: e.value.toJson(),
        },
        'settings': settings,
        'memory': memory,
      };

  Future<void> save() async {
    final file = _file;
    if (_inMemory || file == null) return;
    try {
      await file.writeAsString(jsonEncode(_snapshot()), flush: true);
    } catch (_) {
      _inMemory = true;
    }
  }

  Future<void> addHistory(String expression, String result) async {
    history.insert(0, HistoryEntry.now(expression, result));
    if (history.length > 500) history.length = 500;
    await save();
  }

  Future<void> clearHistory() async {
    history.clear();
    await save();
  }

  Future<void> saveScenario(SavedScenario scenario) async {
    scenarios[scenario.name] = scenario;
    await save();
  }

  Future<void> deleteScenario(String name) async {
    scenarios.remove(name);
    await save();
  }

  /// Exports the full local state as JSON (import/export via clipboard
  /// or the documents folder; no network involved).
  String exportJson() => const JsonEncoder.withIndent('  ').convert(_snapshot());

  bool importJson(String raw) {
    try {
      _apply(jsonDecode(raw) as Map<String, dynamic>);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> saveSettings() async {
    await save();
  }
}
