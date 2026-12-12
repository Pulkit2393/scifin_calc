import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/finance/finance_engine.dart';
import '../core/math/math_engine.dart';
import '../storage/app_storage.dart';
import 'finance_panel.dart';
import 'graph_canvas.dart';
import 'keypad.dart';
import 'theme.dart';

/// The 8 calculator modes (CALC_PRO_SPEC.md §1.2). Cmd+1..8 on desktop.
enum AppMode {
  scientific('Scientific', 'SCIENTIFIC'),
  basic('Basic', 'BASIC'),
  complex('Complex', 'COMPLEX'),
  baseIn('Base In', 'BASE IN'),
  matrix('Matrix', 'MATRIX'),
  equation('Equation', 'EQUATION'),
  graph('Graph', 'GRAPH'),
  finance('Finance', 'FINANCE');

  const AppMode(this.label, this.badge);
  final String label;
  final String badge;
}

/// Hardware-ergonomic shell: MODE modal, gold SHIFT, DRG pills,
/// D-Pad + OK, double-height =, memory registers, drawer pages,
/// responsive Android/macOS layouts (§1–§2, §4.2).
class SciFinShell extends StatefulWidget {
  const SciFinShell({
    super.key,
    required this.storage,
    required this.dark,
    required this.onDarkChanged,
  });

  final AppStorage storage;
  final bool dark;
  final ValueChanged<bool> onDarkChanged;

  @override
  State<SciFinShell> createState() => _SciFinShellState();
}

class _SciFinShellState extends State<SciFinShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final FocusNode _kbdFocus = FocusNode();
  bool _editableFocused = false;

  AppMode _mode = AppMode.scientific;
  AngleUnit _angle = AngleUnit.deg;
  bool _complexPolar = false; // false = REC, true = POL
  Radix _radix = Radix.dec;

  String _expr = '';
  int _cursor = 0;
  String? _resultText;
  String? _errorText;
  double? _lastValue;
  ComplexNumber? _lastComplex;
  double _ans = 0;
  final Map<String, double> _memory = {'M1': 0, 'M2': 0, 'M3': 0, 'M4': 0};
  String _activeMemory = 'M1';

  bool _shift = false;
  bool _shiftLocked = false;
  bool _hyp = false;
  bool _fracDisplay = false;
  DateTime? _lastShiftPress;
  int _histCursor = -1;

  // Settings (persisted via AppStorage.settings).
  int _decimals = -1; // -1 = Float
  bool _thousands = true;
  bool _haptics = true;
  String _currencyCode = 'USD';
  GroupingMode _grouping = GroupingMode.international;

  // Matrix mode state.
  final Map<String, Matrix> _matrices = {
    'MatA': Matrix.fromRows([
      [1, 2],
      [3, 4],
    ]),
    'MatB': Matrix.fromRows([
      [5, 6],
      [7, 8],
    ]),
    'MatC': Matrix.identity(2),
    'MatD': Matrix.identity(2),
  };
  String _activeMatrix = 'MatA';
  final Map<String, TextEditingController> _cellCtrls = {};
  Matrix? _matrixResult;
  String? _matrixResultLabel;

  // Equation mode state.
  bool _eqLinear = true;
  int _eqN = 3;
  int _eqDegree = 2;
  final List<TextEditingController> _eqCtrls = [];
  String? _eqResultText;

  // Graph mode state.
  final TextEditingController _fCtrl = TextEditingController(text: '6 - x');
  final TextEditingController _gCtrl = TextEditingController(text: '36 / x');
  final TextEditingController _hCtrl = TextEditingController();
  bool _graphDrawn = false;
  int _graphResetToken = 0;
  String? _traceText;

  // Finance cross-mode injection (§4.1).
  Map<String, double> _finSeed = const {};
  int _finSeedNonce = 0;
  FinanceSnapshot? _finSnapshot;
  int _finSnapshotVersion = 0;

  AppStorage get _storage => widget.storage;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChanged);
    // One-time initial focus for shortcut delivery; never re-requested
    // on rebuild, so it can never steal focus from a text field.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_textFieldFocused && _kbdFocus.canRequestFocus) {
        _kbdFocus.requestFocus();
      }
    });
    _memory.addAll(_storage.memory);
    _loadSettings();
    _rebuildEquationCtrls();
    _seedMatrixCells(_activeMatrix);
    _storage.init().then((_) {
      if (!mounted) return;
      setState(() {
        _memory.addAll(_storage.memory);
        _loadSettings();
      });
    });
  }

  void _loadSettings() {
    final s = _storage.settings;
    if (s['defaultAngle'] is String) {
      _angle = AngleUnit.fromLabel(s['defaultAngle'] as String);
    }
    if (s['decimals'] is num) _decimals = (s['decimals'] as num).toInt();
    if (s['thousands'] is bool) _thousands = s['thousands'] as bool;
    if (s['haptics'] is bool) _haptics = s['haptics'] as bool;
    if (s['currencyCode'] is String) {
      _currencyCode = s['currencyCode'] as String;
    }
    if (s['groupingMode'] is String) {
      _grouping = (s['groupingMode'] as String) == 'southAsian'
          ? GroupingMode.southAsian
          : GroupingMode.international;
    }
  }

  Future<void> _saveSettings() async {
    _storage.settings['defaultAngle'] = _angle.label;
    _storage.settings['decimals'] = _decimals;
    _storage.settings['thousands'] = _thousands;
    _storage.settings['haptics'] = _haptics;
    _storage.settings['currencyCode'] = _currencyCode;
    _storage.settings['groupingMode'] = _grouping == GroupingMode.southAsian
        ? 'southAsian'
        : 'international';
    await _storage.saveSettings();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChanged);
    _kbdFocus.dispose();
    _fCtrl.dispose();
    _gCtrl.dispose();
    _hCtrl.dispose();
    for (final c in _eqCtrls) {
      c.dispose();
    }
    for (final c in _cellCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _tap() {
    if (_haptics) HapticFeedback.lightImpact();
  }

  void _consumeShift() {
    if (!_shiftLocked) _shift = false;
  }

  void _pressShift() {
    _tap();
    final now = DateTime.now();
    final doubleTap =
        _lastShiftPress != null &&
        now.difference(_lastShiftPress!).inMilliseconds < 350;
    setState(() {
      if (doubleTap && _shift) {
        _shiftLocked = true;
      } else if (_shiftLocked && doubleTap) {
        _shiftLocked = false;
        _shift = false;
      } else {
        _shift = !_shift;
        if (!_shift) _shiftLocked = false;
      }
    });
    _lastShiftPress = now;
  }

  void _setMode(AppMode mode) {
    setState(() {
      _mode = mode;
      _errorText = null;
    });
    _tap();
  }

  // -------------------------------------------------------------------------
  // Build: shortcuts + scaffold + responsive split.
  // -------------------------------------------------------------------------

  /// True while a text input (EditableText) holds primary focus.
  /// Hardware keystrokes must go to the field, never the LCD.
  bool get _textFieldFocused {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _onFocusChanged() {
    final focused = _textFieldFocused;
    if (focused != _editableFocused && mounted) {
      setState(() => _editableFocused = focused);
    }
  }

  /// Calculator expression keystrokes are blocked while a text field
  /// is focused, and while Finance mode is active (no keypad there).
  bool get _expressionKeysBlocked =>
      _textFieldFocused || _mode == AppMode.finance;

  void _guardedExpression(VoidCallback action) {
    if (_expressionKeysBlocked) return;
    action();
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    final map = <ShortcutActivator, VoidCallback>{};
    for (var i = 0; i < 8; i++) {
      final mode = AppMode.values[i];
      final key = [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit6,
        LogicalKeyboardKey.digit7,
        LogicalKeyboardKey.digit8,
      ][i];
      map[SingleActivator(key, meta: true)] = () => _setMode(mode);
      map[SingleActivator(key, control: true)] = () => _setMode(mode);
    }
    // Keypad bindings are NOT attached at all while Finance is active
    // or any EditableText is focused: CallbackShortcuts would otherwise
    // consume (mark handled) printable keys, and on macOS a handled key
    // event stops the engine from delivering the character to the
    // focused text field. Cmd/Ctrl+digit above stay attached always.
    final attachKeypadKeys = _mode != AppMode.finance && !_editableFocused;
    void insert(String text) => _guardedExpression(() => _onKeyText(text));
    if (attachKeypadKeys) {
      map[const SingleActivator(LogicalKeyboardKey.digit0)] = () => insert('0');
      map[const SingleActivator(LogicalKeyboardKey.digit1)] = () => insert('1');
      map[const SingleActivator(LogicalKeyboardKey.digit2)] = () => insert('2');
      map[const SingleActivator(LogicalKeyboardKey.digit3)] = () => insert('3');
      map[const SingleActivator(LogicalKeyboardKey.digit4)] = () => insert('4');
      map[const SingleActivator(LogicalKeyboardKey.digit5)] = () => insert('5');
      map[const SingleActivator(LogicalKeyboardKey.digit6)] = () => insert('6');
      map[const SingleActivator(LogicalKeyboardKey.digit7)] = () => insert('7');
      map[const SingleActivator(LogicalKeyboardKey.digit8)] = () => insert('8');
      map[const SingleActivator(LogicalKeyboardKey.digit9)] = () => insert('9');
      map[const SingleActivator(LogicalKeyboardKey.period)] = () => insert('.');
      map[const SingleActivator(LogicalKeyboardKey.comma)] = () => insert(',');
      map[const SingleActivator(LogicalKeyboardKey.minus)] = () => insert('-');
      map[const SingleActivator(LogicalKeyboardKey.equal)] = () => insert('=');
      map[const SingleActivator(LogicalKeyboardKey.slash)] = () => insert('/');
      map[const SingleActivator(LogicalKeyboardKey.asterisk)] = () =>
          insert('*');
      map[const SingleActivator(LogicalKeyboardKey.enter)] = () =>
          _guardedExpression(_onEquals);
      map[const SingleActivator(LogicalKeyboardKey.numpadEnter)] = () =>
          _guardedExpression(_onEquals);
      map[const SingleActivator(LogicalKeyboardKey.backspace)] = () =>
          _guardedExpression(_onDel);
      map[const SingleActivator(LogicalKeyboardKey.arrowLeft)] = () =>
          _guardedExpression(() => _moveCursor(-1));
      map[const SingleActivator(LogicalKeyboardKey.arrowRight)] = () =>
          _guardedExpression(() => _moveCursor(1));
      map[const SingleActivator(LogicalKeyboardKey.arrowUp)] = () =>
          _guardedExpression(() => _dpad('up'));
      map[const SingleActivator(LogicalKeyboardKey.arrowDown)] = () =>
          _guardedExpression(() => _dpad('down'));
    }
    if (!_editableFocused) {
      map[const SingleActivator(LogicalKeyboardKey.escape)] = _onEscape;
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: _shortcuts(),
      child: Focus(
        focusNode: _kbdFocus,
        onKeyEvent: (node, event) {
          // Focus-aware guard: keystrokes belong to the focused
          // EditableText; never steal them for the calculator LCD.
          if (_textFieldFocused) return KeyEventResult.ignored;
          return KeyEventResult.ignored;
        },
        child: PopScope(
          // Android system Back / edge-swipe: drawer closes first
          // (its route pops above this one), then any non-Scientific
          // mode returns to Scientific; the app exits only from
          // Scientific with nothing open above the home route.
          canPop: _mode == AppMode.scientific,
          onPopInvokedWithResult: _handleSystemBack,
          child: Scaffold(
            key: _scaffoldKey,
            appBar: _buildStatusBar(context),
            drawer: _buildDrawer(context),
            body: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 760) {
                  if (_mode == AppMode.finance) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: 390, child: _buildFinancePanel()),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: FinanceDashboard(
                            key: ValueKey(_finSnapshotVersion),
                            snapshot:
                                _finSnapshot ??
                                const FinanceSnapshot(
                                  resultLines: [
                                    'Run a calculation to see analytics.',
                                  ],
                                ),
                            chartHeight: 240,
                          ),
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 420, child: _buildLeftPane(context)),
                      const VerticalDivider(width: 1),
                      Expanded(child: _buildRightPane(context)),
                    ],
                  );
                }
                return _buildLeftPane(context);
              },
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildStatusBar(BuildContext context) {
    final theme = Theme.of(context);
    return AppBar(
      leadingWidth: _mode != AppMode.scientific ? 100 : null,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.menu),
            tooltip: 'Menu',
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
          if (_mode != AppMode.scientific)
            IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Back to Scientific',
              onPressed: () => _setMode(AppMode.scientific),
            ),
        ],
      ),
      title: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              setState(() => _angle = _angle.next());
              _saveSettings();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _angle.label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (_mode == AppMode.complex)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _complexPolar = !_complexPolar),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _complexPolar ? 'POL' : 'REC',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          if (_mode == AppMode.baseIn)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _radix = _radix.next()),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _radix.label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          if (_shift || _shiftLocked)
            Container(
              margin: const EdgeInsets.only(left: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: kShiftGold,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _shiftLocked ? 'SHIFT LOCK' : 'SHIFT',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Colors.black,
                ),
              ),
            ),
          const Spacer(),
          Flexible(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _openModeDialog,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: kModeBlue,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'MODE',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _openModeDialog,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _mode.badge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Icon(Icons.arrow_drop_down, size: 16),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDrawer(BuildContext context) {
    Widget item(IconData icon, String title, Widget page) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      onTap: () {
        Navigator.pop(context);
        Navigator.push(context, MaterialPageRoute(builder: (_) => page));
      },
    );
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const DrawerHeader(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Text(
                'SciFin Calc',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.swap_horiz),
            title: const Text('Switch Mode'),
            subtitle: Text(_mode.label),
            onTap: () {
              Navigator.pop(context);
              _openModeDialog();
            },
          ),
          item(Icons.settings, 'Settings', _buildSettingsPage()),
          item(Icons.history, 'History', _buildHistoryPage()),
          item(Icons.bookmark, 'Saved Scenarios', _buildScenariosPage()),
          item(Icons.help_outline, 'Help', _buildHelpPage()),
          item(Icons.info_outline, 'About', _buildAboutPage()),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Panes: left = display + keypad/inputs; right = viewer (§4.2).
  // -------------------------------------------------------------------------

  Widget _buildFinancePanel() {
    return FinancePanel(
      seed: _finSeed,
      seedNonce: _finSeedNonce,
      currencyCode: _currencyCode,
      groupingMode: _grouping,
      onPreferencesChanged: (code, grouping) {
        setState(() {
          _currencyCode = code;
          _grouping = grouping;
        });
        _saveSettings();
      },
      onSnapshotChanged: (snapshot) {
        setState(() {
          _finSnapshot = snapshot;
          _finSnapshotVersion++;
        });
      },
    );
  }

  Widget _buildLeftPane(BuildContext context) {
    if (_mode == AppMode.finance) {
      // No LCD in Finance: the full height belongs to the workspace.
      return _buildFinancePanel();
    }
    if (_mode == AppMode.graph && _graphDrawn) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildGraphSetup(context),
          Expanded(child: _buildGraphCanvas(context)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDisplay(context),
        Expanded(child: SingleChildScrollView(child: _buildModeBody(context))),
      ],
    );
  }

  Widget _buildRightPane(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDisplay(context),
        Expanded(child: _buildViewer(context)),
      ],
    );
  }

  Widget _buildModeBody(BuildContext context) {
    return switch (_mode) {
      AppMode.scientific => _buildScientificKeypad(context),
      AppMode.basic => _buildBasicKeypad(context),
      AppMode.complex => _buildScientificKeypad(context),
      AppMode.baseIn => _buildBaseKeypad(context),
      AppMode.matrix => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildScientificKeypad(context),
          _buildMatrixEditor(context),
        ],
      ),
      AppMode.equation => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildEquationEditor(context),
          _buildScientificKeypad(context),
        ],
      ),
      AppMode.graph => _buildGraphSetup(context),
      AppMode.finance => const SizedBox.shrink(),
    };
  }

  Widget _buildViewer(BuildContext context) {
    switch (_mode) {
      case AppMode.matrix:
        return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildMatrixEditor(context),
              if (_matrixResult != null) ...[
                const SizedBox(height: 12),
                _matrixResultCard(context),
              ],
            ],
          ),
        );
      case AppMode.graph:
        return _graphDrawn
            ? _buildGraphCanvas(context)
            : _buildGraphSetup(context);
      case AppMode.baseIn:
        return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildBaseConversions(context),
              const SizedBox(height: 12),
              _buildHistoryTape(context, limit: 12),
            ],
          ),
        );
      case AppMode.equation:
        return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildEquationEditor(context),
              const SizedBox(height: 12),
              _buildHistoryTape(context, limit: 8),
            ],
          ),
        );
      default:
        return Padding(
          padding: const EdgeInsets.all(12),
          child: _buildHistoryTape(context, limit: 30),
        );
    }
  }

  Widget _buildDisplay(BuildContext context) {
    final theme = Theme.of(context);
    final cursorExpr = _cursor >= 0 && _cursor <= _expr.length
        ? '${_expr.substring(0, _cursor)}│${_expr.substring(_cursor)}'
        : _expr;
    final showChips =
        _lastValue != null &&
        (_mode == AppMode.scientific ||
            _mode == AppMode.basic ||
            _mode == AppMode.complex ||
            _mode == AppMode.equation);
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _expr.isEmpty ? '0' : cursorExpr,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            if (_errorText != null)
              Text(
                _errorText!,
                textAlign: TextAlign.right,
                style: TextStyle(color: theme.colorScheme.error, fontSize: 15),
              )
            else if (_resultText != null)
              SelectableText(
                '= $_resultText',
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (showChips) _buildSendToChips(context),
          ],
        ),
      ),
    );
  }

  Widget _buildSendToChips(BuildContext context) {
    final v = _lastValue!;
    Widget chip(String label, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ActionChip(label: Text(label), onPressed: onTap),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        alignment: WrapAlignment.end,
        children: [
          chip('→ DCA', () {
            setState(() {
              _finSeed = {'dcaMonthly': v};
              _finSeedNonce++;
              _mode = AppMode.finance;
            });
          }),
          chip('→ Drawdown', () {
            setState(() {
              _finSeed = {'drawdownCorpus': v};
              _finSeedNonce++;
              _mode = AppMode.finance;
            });
          }),
          chip('→ XIRR', () {
            setState(() {
              _finSeed = {'xirrAmount': v};
              _finSeedNonce++;
              _mode = AppMode.finance;
            });
          }),
          chip('→ TVM', () {
            setState(() {
              _finSeed = {'tvmPv': v};
              _finSeedNonce++;
              _mode = AppMode.finance;
            });
          }),
        ],
      ),
    );
  }

  String _numText(double v) => v == v.truncateToDouble() && v.abs() < 1e15
      ? v.toInt().toString()
      : v.toString();

  // -------------------------------------------------------------------------
  // Keypad construction (§2.1–§2.2). Handlers resolve SHIFT legends.
  // -------------------------------------------------------------------------

  Widget _k(
    String id,
    String label, {
    String? shift,
    CalcKeyKind kind = CalcKeyKind.normal,
    bool enabled = true,
    bool shiftedOverride = false,
  }) => CalcKeyButton(
    label: label,
    shiftLabel: shift,
    shifted: _shift || shiftedOverride,
    locked: _shiftLocked,
    kind: kind,
    enabled: enabled,
    onPressed: () => _onKey(id),
  );

  Widget _controlCluster(BuildContext context) {
    return Column(
      children: [
        keyRow([
          _k('shift', 'SHIFT', kind: CalcKeyKind.shift),
          _k('mode', 'MODE', shift: 'SET', kind: CalcKeyKind.mode),
          _k('drg', 'DRG', shift: 'DRG>'),
          _k('mr', 'MR', shift: 'RCL', kind: CalcKeyKind.memory),
          _k('ms', 'MS', shift: 'STO', kind: CalcKeyKind.memory),
          _k('mplus', 'M+', shift: 'M−', kind: CalcKeyKind.memory),
        ], height: 54),
        keyRow([
          _k('dleft', '◀'),
          _k('dup', '▲'),
          _k('ok', 'OK', kind: CalcKeyKind.equals),
          _k('ddown', '▼'),
          _k('dright', '▶'),
        ], height: 44),
      ],
    );
  }

  Widget _buildScientificKeypad(BuildContext context) {
    final complex = _mode == AppMode.complex;
    final matrix = _mode == AppMode.matrix;
    String inv(String f) => _hyp ? '${f}⁻¹h' : '${f}⁻¹';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _controlCluster(context),
        keyRow([
          _k('hyp', _hyp ? 'HYP●' : 'HYP', shift: 'FRAC'),
          _k('sin', 'SIN', shift: inv('sin')),
          _k('cos', 'COS', shift: inv('cos')),
          _k('tan', 'TAN', shift: inv('tan')),
          _k('ln', 'LN', shift: 'eˣ'),
          _k('log', 'LOG₁₀', shift: 'logn'),
        ]),
        keyRow([
          _k('lp', '(', shift: 'abs'),
          _k('rp', ')', shift: '%'),
          _k('inv', 'X⁻¹', shift: 'n!'),
          _k('sqrtk', '²√', shift: '³√'),
          _k('sqk', 'X²', shift: 'x³'),
          _k('powk', 'Yˣ', shift: 'ˣ√'),
        ]),
        keyRow([
          _k('d7', '7', shift: matrix ? 'dim' : null),
          _k('d8', '8', shift: matrix ? 'data' : null),
          _k('d9', '9', shift: matrix ? 'mat' : null),
          _k('del', 'DEL', shift: 'ok', kind: CalcKeyKind.danger),
          _k('ac', 'AC', shift: 'history', kind: CalcKeyKind.danger),
        ]),
        keyRow([
          _k('d4', '4', shift: matrix ? 'trn' : null),
          _k('d5', '5', shift: complex ? 'rec/pol' : (matrix ? 'inv' : null)),
          _k('d6', '6', shift: complex ? '∠' : (matrix ? 'det' : null)),
          _k('mul', '×', shift: complex ? 'i' : null),
          _k('div', '÷', shift: 'arg'),
        ]),
        SizedBox(
          height: 118,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  children: [
                    keyRow([
                      _k('d1', '1', shift: 'nPr'),
                      _k('d2', '2', shift: 'nCr'),
                      _k('d3', '3', shift: 'convert'),
                      _k('add', '+', shift: 'π'),
                    ], height: 56),
                    keyRow([
                      _k('d0', '0', shift: 'const'),
                      _k('dot', '.', shift: 'rnd'),
                      _k('pm', '±', shift: 'x10ˣ'),
                      _k('sub', '−', shift: 'e'),
                    ], height: 56),
                  ],
                ),
              ),
              Expanded(
                child: _k('eq', '=', shift: 'ans', kind: CalcKeyKind.equals),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBasicKeypad(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        keyRow([
          _k('shift', 'SHIFT', kind: CalcKeyKind.shift),
          _k('mode', 'MODE', shift: 'SET', kind: CalcKeyKind.mode),
          _k('mr', 'MR', shift: 'RCL', kind: CalcKeyKind.memory),
          _k('ms', 'MS', shift: 'STO', kind: CalcKeyKind.memory),
          _k('mplus', 'M+', shift: 'M−', kind: CalcKeyKind.memory),
        ], height: 52),
        keyRow([
          _k('lp', '(', shift: 'abs'),
          _k('rp', ')', shift: '%'),
          _k('inv', 'X⁻¹', shift: 'n!'),
          _k('powk', 'Yˣ', shift: 'ˣ√'),
          _k('sqrtk', '²√', shift: '³√'),
        ]),
        keyRow([
          _k('d7', '7', shift: 'FRAC'),
          _k('d8', '8', shift: 'π'),
          _k('d9', '9', shift: 'x10ˣ'),
          _k('ac', 'AC', shift: 'history', kind: CalcKeyKind.danger),
        ]),
        keyRow([
          _k('d4', '4'),
          _k('d5', '5'),
          _k('d6', '6'),
          _k('del', 'DEL', shift: 'ok', kind: CalcKeyKind.danger),
        ]),
        keyRow([_k('d1', '1'), _k('d2', '2'), _k('d3', '3'), _k('pm', '±')]),
        SizedBox(
          height: 118,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  children: [
                    keyRow([
                      _k('d0', '0'),
                      _k('mul', '×'),
                      _k('add', '+'),
                    ], height: 56),
                    keyRow([
                      _k('dot', '.'),
                      _k('div', '÷'),
                      _k('sub', '−'),
                    ], height: 56),
                  ],
                ),
              ),
              Expanded(
                child: _k('eq', '=', shift: 'ans', kind: CalcKeyKind.equals),
              ),
            ],
          ),
        ),
        keyRow([
          _k('drg', 'DRG', shift: 'DRG>'),
          _k('dleft', '◀'),
          _k('dup', '▲'),
          _k('ddown', '▼'),
          _k('dright', '▶'),
          _k('ok', 'OK', kind: CalcKeyKind.equals),
        ], height: 46),
      ],
    );
  }

  Widget _buildBaseKeypad(BuildContext context) {
    final hex = _radix == Radix.hex;
    bool digitEnabled(int d) => switch (_radix) {
      Radix.bin => d < 2,
      Radix.oct => d < 8,
      _ => true,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _controlCluster(context),
        keyRow([
          _k('hexA', 'A', enabled: hex),
          _k('hexB', 'B', enabled: hex),
          _k('hexC', 'C', enabled: hex),
          _k('hexD', 'D', enabled: hex),
          _k('hexE', 'E', enabled: hex),
          _k('hexF', 'F', enabled: hex),
        ]),
        keyRow([
          _k('lp', '('),
          _k('rp', ')'),
          _k('radDec', 'DEC'),
          _k('radBin', 'BIN'),
          _k('radOct', 'OCT'),
          _k('radHex', 'HEX'),
        ]),
        keyRow([
          _k('d7', '7', shift: 'and', enabled: digitEnabled(7)),
          _k('d8', '8', shift: 'or', enabled: digitEnabled(8)),
          _k('d9', '9', shift: 'xor', enabled: digitEnabled(9)),
          _k('del', 'DEL', shift: 'ok', kind: CalcKeyKind.danger),
          _k('ac', 'AC', shift: 'history', kind: CalcKeyKind.danger),
        ]),
        keyRow([
          _k('d4', '4', shift: 'not', enabled: digitEnabled(4)),
          _k('d5', '5', shift: '<<', enabled: digitEnabled(5)),
          _k('d6', '6', shift: '>>', enabled: digitEnabled(6)),
          _k('mul', '×'),
          _k('div', '÷'),
        ]),
        SizedBox(
          height: 118,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  children: [
                    keyRow([
                      _k('d1', '1', enabled: digitEnabled(1)),
                      _k('d2', '2', enabled: digitEnabled(2)),
                      _k('d3', '3', enabled: digitEnabled(3)),
                      _k('add', '+'),
                    ], height: 56),
                    keyRow([
                      _k('d0', '0', enabled: digitEnabled(0)),
                      _k('dot', '.', enabled: false),
                      _k('pm', '±'),
                      _k('sub', '−'),
                    ], height: 56),
                  ],
                ),
              ),
              Expanded(child: _k('eq', '=', kind: CalcKeyKind.equals)),
            ],
          ),
        ),
        _buildBaseConversions(context),
      ],
    );
  }

  Widget _buildBaseConversions(BuildContext context) {
    int? value;
    try {
      if (_expr.trim().isNotEmpty) {
        value = BaseEngine.evaluate(_expr, _radix);
      }
    } catch (_) {
      value = null;
    }
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (value == null)
              const Text('Live conversions appear here as you type.')
            else
              for (final entry in BaseEngine.convertAll(value).entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 52,
                        child: Text(
                          entry.key.label,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SelectableText(
                          entry.value,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            color: entry.key == _radix
                                ? theme.colorScheme.primary
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Key handling.
  // -------------------------------------------------------------------------

  EvalContext get _ctx => EvalContext(
    angleUnit: _angle,
    ans: _ans,
    memory: Map<String, double>.from(_memory),
  );

  void _insert(String text) {
    setState(() {
      if (_resultText != null &&
          text.isNotEmpty &&
          (text[0].compareTo('0') >= 0 && text[0].compareTo('9') <= 0 ||
              text == '.')) {
        // Typing a digit after = starts a fresh expression.
        _expr = text;
        _cursor = text.length;
      } else {
        _expr = _expr.substring(0, _cursor) + text + _expr.substring(_cursor);
        _cursor += text.length;
      }
      _resultText = null;
      _lastValue = null;
      _errorText = null;
      _histCursor = -1;
    });
  }

  void _onKeyText(String text) {
    _tap();
    _insert(text);
  }

  void _onDel() {
    setState(() {
      if (_cursor > 0 && _expr.isNotEmpty) {
        _expr = _expr.substring(0, _cursor - 1) + _expr.substring(_cursor);
        _cursor--;
      }
      _resultText = null;
      _errorText = null;
    });
  }

  /// Android system Back / edge-swipe interception (PopScope): close
  /// the drawer if it somehow receives the pop here, else return to
  /// Scientific from any other mode. didPop means the route itself
  /// was allowed to pop (Scientific exit), so do nothing.
  void _handleSystemBack(bool didPop, Object? result) {
    if (didPop) return;
    final scaffold = _scaffoldKey.currentState;
    if (scaffold?.isDrawerOpen ?? false) {
      scaffold!.closeDrawer();
      return;
    }
    if (_mode != AppMode.scientific) {
      _setMode(AppMode.scientific);
    }
  }

  /// Escape (desktop): close the drawer if open; otherwise return to
  /// Scientific from any mode when no modal is open; in Scientific
  /// itself, fall back to AC (clear). Modals handle Escape themselves.
  void _onEscape() {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold?.isDrawerOpen ?? false) {
      scaffold!.closeDrawer();
      return;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    if (_mode != AppMode.scientific) {
      _setMode(AppMode.scientific);
      return;
    }
    _onAc();
  }

  void _onAc() {
    setState(() {
      _expr = '';
      _cursor = 0;
      _resultText = null;
      _errorText = null;
      _lastValue = null;
      _lastComplex = null;
      _histCursor = -1;
    });
  }

  void _moveCursor(int delta) {
    setState(() {
      _cursor = (_cursor + delta).clamp(0, _expr.length);
    });
  }

  void _dpad(String dir) {
    _tap();
    switch (dir) {
      case 'left':
        _moveCursor(-1);
        break;
      case 'right':
        _moveCursor(1);
        break;
      case 'up':
      case 'down':
        if (_storage.history.isEmpty) return;
        setState(() {
          if (dir == 'up') {
            _histCursor = _histCursor < 0
                ? 0
                : (_histCursor + 1).clamp(0, _storage.history.length - 1);
          } else {
            _histCursor = _histCursor <= 0 ? -1 : _histCursor - 1;
          }
          if (_histCursor >= 0) {
            _expr = _storage.history[_histCursor].expression;
            _cursor = _expr.length;
            _resultText = null;
            _errorText = null;
          }
        });
        break;
    }
  }

  String _formatValue(double v) {
    if (!v.isFinite) return v.toString();
    String plain;
    if (_decimals >= 0) {
      plain = v.toStringAsFixed(_decimals);
    } else if (v == v.truncateToDouble() && v.abs() < 1e15) {
      plain = v.toInt().toString();
    } else if (v.abs() >= 1e15 || (v.abs() < 1e-9 && v != 0)) {
      return v.toStringAsExponential(6);
    } else {
      plain = v.toString();
      if (plain.contains('.') && plain.length > 14) {
        plain = v.toStringAsPrecision(12);
      }
    }
    if (plain == '-0') plain = '0';
    if (!_thousands) return plain;
    // Indian grouping without the rupee symbol, preserving decimals/sign.
    final negative = plain.startsWith('-');
    final body = negative ? plain.substring(1) : plain;
    final dot = body.indexOf('.');
    final intPart = dot < 0 ? body : body.substring(0, dot);
    final fracPart = dot < 0 ? '' : body.substring(dot);
    return '${negative ? '-' : ''}${groupIntegerDigits(intPart, _grouping)}$fracPart';
  }

  Future<void> _recordHistory(String expr, String result) async {
    await _storage.addHistory(expr, result);
  }

  void _onEquals() {
    _tap();
    if (_mode == AppMode.equation) {
      _solveEquation();
      return;
    }
    if (_mode == AppMode.matrix) {
      _equalsMatrix();
      return;
    }
    if (_expr.trim().isEmpty) return;
    _consumeShift();
    try {
      if (_mode == AppMode.baseIn) {
        final value = BaseEngine.evaluate(_expr, _radix);
        setState(() {
          _ans = value.toDouble();
          _lastValue = value.toDouble();
          _lastComplex = null;
          _resultText =
              '${_formatValue(value.toDouble())} '
              '(${BaseEngine.formatInteger(value, Radix.bin)}₂ '
              '${BaseEngine.formatInteger(value, Radix.oct)}₈ '
              '${BaseEngine.formatInteger(value, Radix.hex)}₁₆)';
          _errorText = null;
        });
        _recordHistory(_expr, _resultText!);
        return;
      }
      if (_mode == AppMode.complex) {
        final z = ExpressionEngine.evaluateComplex(_expr, context: _ctx);
        final text = _complexPolar ? _polarText(z) : z.toRectString();
        setState(() {
          _lastComplex = z;
          _ans = z.re;
          _lastValue = z.im.abs() <= 1e-9 * (1 + z.abs) ? z.re : null;
          _resultText = text;
          _errorText = null;
        });
        _recordHistory(_expr, text);
        return;
      }
      final value = ExpressionEngine.evaluate(_expr, context: _ctx);
      final text = _fracDisplay
          ? (rationalFromDecimal(value)?.toImproperString() ??
                _formatValue(value))
          : _formatValue(value);
      setState(() {
        _ans = value;
        _lastValue = value;
        _lastComplex = null;
        _resultText = text;
        _errorText = null;
      });
      _recordHistory(_expr, text);
    } on MathDomainException catch (e) {
      setState(() {
        _errorText = e.message;
        _resultText = null;
      });
    }
  }

  String _polarText(ComplexNumber z) {
    final p = z.toPolar(_angle);
    final suffix = switch (_angle) {
      AngleUnit.deg => '°',
      AngleUnit.rad => ' rad',
      AngleUnit.gra => 'ᵍ',
    };
    return '${_formatValue(p.r)} ∠ ${_formatValue(p.theta)}$suffix';
  }

  void _equalsMatrix() {
    _syncActiveMatrixFromCells();
    final name = _expr.trim();
    if (_matrices.containsKey(name)) {
      setState(() {
        _activeMatrix = name;
        _matrixResult = _matrices[name];
        _matrixResultLabel = name;
        _resultText = name;
        _errorText = null;
      });
      return;
    }
    try {
      final value = ExpressionEngine.evaluate(_expr, context: _ctx);
      setState(() {
        _ans = value;
        _lastValue = value;
        _resultText = _formatValue(value);
        _errorText = null;
      });
    } on MathDomainException catch (e) {
      setState(() => _errorText = e.message);
    }
  }

  void _onKey(String id) {
    _tap();
    if (id == 'shift') {
      _pressShift();
      return;
    }
    final shifted = _shift;
    if (id == 'dleft') {
      _dpad('left');
      _consumeShift();
      return;
    }
    if (id == 'dright') {
      _dpad('right');
      _consumeShift();
      return;
    }
    if (id == 'dup') {
      _dpad('up');
      _consumeShift();
      return;
    }
    if (id == 'ddown') {
      _dpad('down');
      _consumeShift();
      return;
    }
    if (id == 'ok') {
      _onEquals();
      _consumeShift();
      return;
    }
    if (id == 'mode') {
      _consumeShift();
      if (shifted) {
        _openPage(_buildSettingsPage());
      } else {
        _openModeDialog();
      }
      return;
    }
    if (id == 'del') {
      _consumeShift();
      if (shifted) {
        _onEquals();
      } else {
        _onDel();
      }
      return;
    }
    if (id == 'ac') {
      _consumeShift();
      if (shifted) {
        _openPage(_buildHistoryPage());
      } else {
        _onAc();
      }
      return;
    }
    if (id == 'eq') {
      if (shifted) {
        _consumeShift();
        _insert('Ans');
      } else {
        _onEquals();
      }
      return;
    }
    if (id == 'mr') {
      _consumeShift();
      if (shifted) {
        _pickMemory((name) => _insert(name));
      } else {
        _insert(_activeMemory);
      }
      return;
    }
    if (id == 'ms') {
      _consumeShift();
      if (shifted) {
        _pickMemory((name) => _storeMemory(name));
      } else {
        _storeMemory(_activeMemory);
      }
      return;
    }
    if (id == 'mplus') {
      _consumeShift();
      _adjustMemory(shifted ? -1 : 1);
      return;
    }
    if (id == 'drg') {
      _consumeShift();
      if (shifted) {
        _convertAngleDisplay();
      } else {
        setState(() => _angle = _angle.next());
        _saveSettings();
      }
      return;
    }
    if (id == 'hyp') {
      _consumeShift();
      if (shifted) {
        setState(() {
          _fracDisplay = !_fracDisplay;
          if (_fracDisplay && _lastValue != null) {
            _resultText =
                rationalFromDecimal(_lastValue!)?.toImproperString() ??
                _formatValue(_lastValue!);
          } else if (_lastValue != null) {
            _resultText = _formatValue(_lastValue!);
          }
        });
      } else {
        setState(() => _hyp = !_hyp);
      }
      return;
    }
    _consumeShift();
    _handleFunctionOrDigit(id, shifted);
  }

  void _handleFunctionOrDigit(String id, bool shifted) {
    // Base-mode radix switchers and hex letters.
    if (id == 'radDec') return setState(() => _radix = Radix.dec);
    if (id == 'radBin') return setState(() => _radix = Radix.bin);
    if (id == 'radOct') return setState(() => _radix = Radix.oct);
    if (id == 'radHex') return setState(() => _radix = Radix.hex);
    if (id.startsWith('hex')) {
      return _insert(id.substring(3).toUpperCase());
    }

    // Matrix-mode SHIFT operators on the digit row.
    if (_mode == AppMode.matrix && shifted) {
      switch (id) {
        case 'd7':
          _showMatrixDimDialog();
          return;
        case 'd8':
          _showMatrixDataDialog();
          return;
        case 'd9':
          _insert(_activeMatrix);
          return;
        case 'd4':
          _matrixOperator('trn');
          return;
        case 'd5':
          _matrixOperator('inv');
          return;
        case 'd6':
          _matrixOperator('det');
          return;
      }
    }

    // Base-mode SHIFT bitwise legends.
    if (_mode == AppMode.baseIn && shifted) {
      final ops = <String, String>{
        'd7': ' AND ',
        'd8': ' OR ',
        'd9': ' XOR ',
        'd4': 'NOT ',
        'd5': ' << ',
        'd6': ' >> ',
      };
      final op = ops[id];
      if (op != null) return _insert(op);
    }

    // Complex-mode SHIFT legends.
    if (_mode == AppMode.complex && shifted) {
      if (id == 'd5') {
        setState(() => _complexPolar = !_complexPolar);
        if (_lastComplex != null) {
          setState(
            () => _resultText = _complexPolar
                ? _polarText(_lastComplex!)
                : _lastComplex!.toRectString(),
          );
        }
        return;
      }
      if (id == 'd6') return _insert('∠');
      if (id == 'mul') return _insert('i');
      if (id == 'div') return _insert('arg(');
    }

    if (id.startsWith('d') && id.length == 2) {
      final digit = id.substring(1);
      if (shifted) {
        // Equation mode: SHIFT+3 solves (§2.2-F).
        if (_mode == AppMode.equation && id == 'd3') {
          _solveEquation();
          return;
        }
        // Basic mode SHIFT legends (§2.2-B).
        if (_mode == AppMode.basic) {
          if (id == 'd7') {
            setState(() {
              _fracDisplay = !_fracDisplay;
              if (_fracDisplay && _lastValue != null) {
                _resultText =
                    rationalFromDecimal(_lastValue!)?.toImproperString() ??
                    _formatValue(_lastValue!);
              } else if (_lastValue != null) {
                _resultText = _formatValue(_lastValue!);
              }
            });
            return;
          }
          if (id == 'd8') return _insert('π');
          if (id == 'd9') return _insert('E');
        }
        switch (id) {
          case 'd1':
            return _insert(' nPr ');
          case 'd2':
            return _insert(' nCr ');
          case 'd3':
            _showConverterDialog();
            return;
          case 'd0':
            _showConstantsDialog();
            return;
        }
      }
      return _insert(digit);
    }

    switch (id) {
      case 'sin':
      case 'cos':
      case 'tan':
        final base = id;
        if (shifted) {
          _insert(_hyp ? 'a${base}h(' : 'a${base}(');
        } else {
          _insert(_hyp ? '${base}h(' : '$base(');
        }
        return;
      case 'ln':
        _insert(shifted ? 'e^(' : 'ln(');
        return;
      case 'log':
        _insert(shifted ? 'logn(' : 'log10(');
        return;
      case 'lp':
        _insert(shifted ? 'abs(' : '(');
        return;
      case 'rp':
        _insert(shifted ? '%' : ')');
        return;
      case 'inv':
        _insert(shifted ? '!' : '⁻¹');
        return;
      case 'sqrtk':
        _insert(shifted ? 'cbrt(' : 'sqrt(');
        return;
      case 'sqk':
        _insert(shifted ? '³' : '²');
        return;
      case 'powk':
        _insert(shifted ? ' nroot ' : '^');
        return;
      case 'mul':
        _insert('*');
        return;
      case 'div':
        if (shifted) return _insert('arg(');
        _insert('/');
        return;
      case 'add':
        _insert(shifted ? 'π' : '+');
        return;
      case 'sub':
        _insert(shifted ? 'e' : '-');
        return;
      case 'dot':
        if (shifted) {
          final rnd = (DateTime.now().microsecondsSinceEpoch % 10000) / 10000;
          _insert(rnd.toStringAsFixed(4));
        } else {
          _insert('.');
        }
        return;
      case 'pm':
        if (shifted) {
          _insert('E');
        } else {
          setState(() {
            _expr = _expr.startsWith('-') ? _expr.substring(1) : '-$_expr';
            _cursor = _expr.length;
          });
        }
        return;
    }
  }

  void _storeMemory(String name) {
    double? value = _lastValue;
    if (value == null && _expr.trim().isNotEmpty) {
      try {
        value = ExpressionEngine.evaluate(_expr, context: _ctx);
      } catch (_) {
        value = null;
      }
    }
    if (value == null) {
      setState(() => _errorText = 'Nothing to store');
      return;
    }
    setState(() {
      _activeMemory = name;
      _memory[name] = value!;
      _storage.memory[name] = value;
      _resultText = '$name = ${_formatValue(value)}';
      _errorText = null;
    });
    _storage.save();
  }

  void _adjustMemory(double sign) {
    double? value = _lastValue;
    if (value == null && _expr.trim().isNotEmpty) {
      try {
        value = ExpressionEngine.evaluate(_expr, context: _ctx);
      } catch (_) {
        return;
      }
    }
    if (value == null) return;
    setState(() {
      _memory[_activeMemory] = (_memory[_activeMemory] ?? 0) + sign * value!;
      _storage.memory[_activeMemory] = _memory[_activeMemory]!;
      _resultText = '$_activeMemory = ${_formatValue(_memory[_activeMemory]!)}';
    });
    _storage.save();
  }

  void _convertAngleDisplay() {
    double? value = _lastValue;
    if (value == null && _expr.trim().isNotEmpty) {
      try {
        value = ExpressionEngine.evaluate(_expr, context: _ctx);
      } catch (_) {
        return;
      }
    }
    if (value == null) return;
    // Re-express the displayed angle in the next unit (deg→rad→gra→deg).
    final converted = switch (_angle) {
      AngleUnit.deg => value * 3.141592653589793 / 180,
      AngleUnit.rad => value * 200 / 180,
      AngleUnit.gra => value * 180 / 200,
    };
    setState(() {
      _expr = _formatValue(converted);
      _cursor = _expr.length;
      _resultText = null;
      _lastValue = null;
    });
  }

  void _openPage(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  void _openModeDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Select mode'),
        children: [
          for (final mode in AppMode.values)
            RadioListTile<AppMode>(
              title: Text(mode.label),
              value: mode,
              groupValue: _mode,
              onChanged: (v) {
                if (v != null) {
                  _setMode(v);
                  Navigator.of(dialogContext).pop();
                }
              },
            ),
        ],
      ),
    );
  }

  void _pickMemory(void Function(String name) onPick) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Memory register'),
        children: [
          for (final name in const ['M1', 'M2', 'M3', 'M4'])
            ListTile(
              title: Text('$name = ${_formatValue(_memory[name] ?? 0)}'),
              onTap: () {
                Navigator.of(dialogContext).pop();
                onPick(name);
              },
            ),
        ],
      ),
    );
  }

  void _showConstantsDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Physical constants'),
        children: [
          for (final c in kPhysicalConstants)
            ListTile(
              title: Text('${c.symbol} — ${c.name}'),
              subtitle: Text('${c.value} ${c.unit}'),
              onTap: () {
                Navigator.of(dialogContext).pop();
                _insert(_numText(c.value));
              },
            ),
        ],
      ),
    );
  }

  void _showConverterDialog() {
    var category = 'Length';
    var from = 'm';
    var to = 'ft';
    final valueCtrl = TextEditingController(
      text: _lastValue != null ? _numText(_lastValue!) : '',
    );
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Unit converter'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<String>(
                  value: category,
                  isExpanded: true,
                  items: [
                    for (final c in [...kLinearUnits.keys, 'Temperature'])
                      DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) => setLocal(() {
                    category = v!;
                    from = unitsInCategory(category).first;
                    to = unitsInCategory(category).length > 1
                        ? unitsInCategory(category)[1]
                        : from;
                  }),
                ),
                DropdownButton<String>(
                  value: from,
                  isExpanded: true,
                  items: [
                    for (final u in unitsInCategory(category))
                      DropdownMenuItem(value: u, child: Text(u)),
                  ],
                  onChanged: (v) => setLocal(() => from = v!),
                ),
                const Icon(Icons.swap_vert),
                DropdownButton<String>(
                  value: to,
                  isExpanded: true,
                  items: [
                    for (final u in unitsInCategory(category))
                      DropdownMenuItem(value: u, child: Text(u)),
                  ],
                  onChanged: (v) => setLocal(() => to = v!),
                ),
                TextField(
                  controller: valueCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Value'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(valueCtrl.text.trim());
                if (v == null) return;
                try {
                  final result = convertUnit(v, from, to);
                  Navigator.of(dialogContext).pop();
                  setState(() {
                    _resultText = '$v $from = ${_formatValue(result)} $to';
                    _errorText = null;
                  });
                } catch (e) {
                  setLocal(() {});
                  ScaffoldMessenger.of(dialogContext)
                      .showSnackBar(SnackBar(content: Text(e.toString())));
                }
              },
              child: const Text('Convert'),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Matrix mode (§2.2-E, §3.5).
  // -------------------------------------------------------------------------

  void _seedMatrixCells(String name) {
    final m = _matrices[name]!;
    for (var i = 0; i < m.rows; i++) {
      for (var j = 0; j < m.cols; j++) {
        final key = '${name}_${i}_$j';
        // putIfAbsent: never clobber an in-progress cell edit on rebuild.
        _cellCtrls.putIfAbsent(
          key,
          () => TextEditingController(text: _numText(m.data[i][j])),
        );
      }
    }
  }

  void _syncActiveMatrixFromCells() {
    final m = _matrices[_activeMatrix]!;
    try {
      final rows = [
        for (var i = 0; i < m.rows; i++)
          [
            for (var j = 0; j < m.cols; j++)
              double.tryParse(
                    _cellCtrls['${_activeMatrix}_${i}_$j']?.text.trim() ?? '',
                  ) ??
                  0,
          ],
      ];
      _matrices[_activeMatrix] = Matrix.fromRows(rows);
    } catch (_) {
      // Invalid cell text keeps the previous matrix.
    }
  }

  void _selectMatrix(String name) {
    _syncActiveMatrixFromCells();
    setState(() {
      _activeMatrix = name;
      _seedMatrixCells(name);
    });
  }

  void _resizeActiveMatrix(int rows, int cols) {
    _syncActiveMatrixFromCells();
    final old = _matrices[_activeMatrix]!;
    final resized = Matrix.zeros(rows, cols);
    for (var i = 0; i < rows && i < old.rows; i++) {
      for (var j = 0; j < cols && j < old.cols; j++) {
        resized.data[i][j] = old.data[i][j];
      }
    }
    setState(() {
      for (final key
          in _cellCtrls.keys
              .where((k) => k.startsWith('${_activeMatrix}_'))
              .toList()) {
        _cellCtrls.remove(key)?.dispose();
      }
      _matrices[_activeMatrix] = resized;
      _seedMatrixCells(_activeMatrix);
    });
  }

  /// One-tap sparse presets on the active matrix (Rule of 9 §2.2):
  /// Identity (I), Zero (0), Clear (blank cells, read back as 0).
  void _presetMatrix(String kind) {
    _syncActiveMatrixFromCells();
    final m = _matrices[_activeMatrix]!;
    setState(() {
      for (var i = 0; i < m.rows; i++) {
        for (var j = 0; j < m.cols; j++) {
          final ctrl = _cellCtrls['${_activeMatrix}_${i}_$j'];
          if (ctrl == null) continue;
          ctrl.text = switch (kind) {
            'identity' => i == j ? '1' : '0',
            'zero' => '0',
            _ => '',
          };
        }
      }
    });
    _syncActiveMatrixFromCells();
  }

  void _showMatrixDimDialog() {
    _syncActiveMatrixFromCells();
    final current = _matrices[_activeMatrix]!;
    var rows = current.rows;
    var cols = current.cols;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text('Dimensions — $_activeMatrix (1–9)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Rows', style: TextStyle(fontWeight: FontWeight.w700)),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (var d = 1; d <= 9; d++)
                    ChoiceChip(
                      label: Text('$d'),
                      selected: rows == d,
                      onSelected: (_) => setLocal(() => rows = d),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Text('Cols', style: TextStyle(fontWeight: FontWeight.w700)),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (var d = 1; d <= 9; d++)
                    ChoiceChip(
                      label: Text('$d'),
                      selected: cols == d,
                      onSelected: (_) => setLocal(() => cols = d),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                _resizeActiveMatrix(rows, cols);
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Set'),
            ),
          ],
        ),
      ),
    );
  }

  void _showMatrixDataDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Data — $_activeMatrix'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(child: _buildMatrixEditor(context)),
        ),
        actions: [
          TextButton(
            onPressed: () {
              _syncActiveMatrixFromCells();
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _matrixOperator(String op) {
    _syncActiveMatrixFromCells();
    final m = _matrices[_activeMatrix]!;
    try {
      switch (op) {
        case 'det':
          final d = m.determinant();
          setState(() {
            _ans = d;
            _lastValue = d;
            _resultText = 'det($_activeMatrix) = ${_formatValue(d)}';
            _matrixResult = null;
            _errorText = null;
          });
          break;
        case 'inv':
          final inv = m.inverse();
          setState(() {
            _matrixResult = inv;
            _matrixResultLabel = '$_activeMatrix⁻¹';
            _resultText = '$_activeMatrix⁻¹';
            _errorText = null;
          });
          break;
        case 'trn':
          final t = m.transpose();
          setState(() {
            _matrixResult = t;
            _matrixResultLabel = '$_activeMatrixᵀ';
            _resultText = '$_activeMatrixᵀ';
            _errorText = null;
          });
          break;
      }
    } on MathDomainException catch (e) {
      setState(() => _errorText = e.message);
    }
  }

  void _matrixBinary(String op) {
    _syncActiveMatrixFromCells();
    final a = _matrices['MatA']!;
    final b = _matrices['MatB']!;
    try {
      final result = switch (op) {
        'add' => a.add(b),
        'sub' => a.sub(b),
        'mul' => a.mul(b),
        'rref' => a.rref(),
        _ => a,
      };
      final label = switch (op) {
        'add' => 'MatA + MatB',
        'sub' => 'MatA − MatB',
        'mul' => 'MatA × MatB',
        'rref' => 'rref(MatA)',
        _ => 'MatA',
      };
      setState(() {
        _matrixResult = result;
        _matrixResultLabel = label;
        _resultText = label;
        _errorText = null;
      });
    } on MathDomainException catch (e) {
      setState(() => _errorText = e.message);
    }
  }

  Widget _matrixGrid(Matrix m) {
    Widget cell(String t, {bool header = false}) => Container(
      width: 56,
      margin: const EdgeInsets.all(2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: header
          ? null
          : BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
      child: Text(
        t,
        textAlign: TextAlign.center,
        style: header
            ? const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)
            : null,
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              cell('', header: true),
              for (var j = 0; j < m.cols; j++) cell('${j + 1}', header: true),
            ],
          ),
          for (var i = 0; i < m.rows; i++)
            Row(
              children: [
                cell('${i + 1}', header: true),
                for (var j = 0; j < m.cols; j++)
                  cell(_formatValue(m.data[i][j])),
              ],
            ),
        ],
      ),
    );
  }

  Widget _matrixResultCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _matrixResultLabel ?? 'Result',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (_matrixResult != null) _matrixGrid(_matrixResult!),
          ],
        ),
      ),
    );
  }

  Widget _buildMatrixEditor(BuildContext context) {
    _seedMatrixCells(_activeMatrix);
    final m = _matrices[_activeMatrix]!;
    final letter = _activeMatrix.substring(3); // A..D
    Widget dimChips(String label, int current, ValueChanged<int> onPick) =>
        Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Text(
                '$label:',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (var d = 1; d <= 9; d++)
              ChoiceChip(
                label: Text('$d'),
                selected: current == d,
                onSelected: (_) => onPick(d),
              ),
          ],
        );
    Widget headerCell(String text, {double w = 56}) => SizedBox(
      width: w,
      child: Center(
        child: Text(
          text,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
      ),
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final name in const ['MatA', 'MatB', 'MatC', 'MatD'])
                  ChoiceChip(
                    label: Text(name),
                    selected: _activeMatrix == name,
                    onSelected: (_) => _selectMatrix(name),
                  ),
                Text(
                  '${m.rows}×${m.cols}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 8),
            dimChips('Rows', m.rows, (d) => _resizeActiveMatrix(d, m.cols)),
            const SizedBox(height: 4),
            dimChips('Cols', m.cols, (d) => _resizeActiveMatrix(m.rows, d)),
            const SizedBox(height: 8),
            // Frozen numeric headers; horizontal scroll on narrow
            // viewports, full grid expanded on wide windows (§2.3).
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      headerCell(letter, w: 42),
                      for (var j = 0; j < m.cols; j++) headerCell('${j + 1}'),
                    ],
                  ),
                  for (var i = 0; i < m.rows; i++)
                    Row(
                      children: [
                        headerCell('$letter${i + 1}', w: 42),
                        for (var j = 0; j < m.cols; j++)
                          SizedBox(
                            width: 56,
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: TextField(
                                controller:
                                    _cellCtrls['${_activeMatrix}_${i}_$j'],
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                      signed: true,
                                    ),
                                textAlign: TextAlign.center,
                                onChanged: (_) => _syncActiveMatrixFromCells(),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ActionChip(
                  label: const Text('Identity (I)'),
                  onPressed: () => _presetMatrix('identity'),
                ),
                ActionChip(
                  label: const Text('Zero (0)'),
                  onPressed: () => _presetMatrix('zero'),
                ),
                ActionChip(
                  label: const Text('Clear'),
                  onPressed: () => _presetMatrix('clear'),
                ),
                ActionChip(
                  label: const Text('det'),
                  onPressed: () => _matrixOperator('det'),
                ),
                ActionChip(
                  label: const Text('inv'),
                  onPressed: () => _matrixOperator('inv'),
                ),
                ActionChip(
                  label: const Text('trn'),
                  onPressed: () => _matrixOperator('trn'),
                ),
                ActionChip(
                  label: const Text('MatA + MatB'),
                  onPressed: () => _matrixBinary('add'),
                ),
                ActionChip(
                  label: const Text('MatA × MatB'),
                  onPressed: () => _matrixBinary('mul'),
                ),
                ActionChip(
                  label: const Text('rref(MatA)'),
                  onPressed: () => _matrixBinary('rref'),
                ),
              ],
            ),
            if (_matrixResult != null) ...[
              const SizedBox(height: 10),
              _matrixResultCard(context),
            ],
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Equation mode (§2.2-F, §3.6).
  // -------------------------------------------------------------------------

  void _rebuildEquationCtrls() {
    for (final c in _eqCtrls) {
      c.dispose();
    }
    _eqCtrls.clear();
    if (_eqLinear) {
      final n = _eqN;
      for (var i = 0; i < n; i++) {
        for (var j = 0; j <= n; j++) {
          final isRhs = j == n;
          final isDiag = j == i;
          _eqCtrls.add(
            TextEditingController(text: isRhs ? '0' : (isDiag ? '1' : '0')),
          );
        }
      }
    } else {
      for (var i = 0; i <= _eqDegree; i++) {
        _eqCtrls.add(TextEditingController(text: i == 0 ? '1' : '0'));
      }
    }
  }

  double _eqValue(int index) {
    final text = _eqCtrls[index].text.trim();
    final v = double.tryParse(text);
    if (v == null) throw FormatException('Invalid number: "$text"');
    return v;
  }

  void _solveEquation() {
    _tap();
    try {
      if (_eqLinear) {
        final n = _eqN;
        final a = [
          for (var i = 0; i < n; i++)
            [for (var j = 0; j < n; j++) _eqValue(i * (n + 1) + j)],
        ];
        final b = [for (var i = 0; i < n; i++) _eqValue(i * (n + 1) + n)];
        final sol = EquationEngine.solveLinear(a, b);
        final labels = [for (var i = 0; i < n; i++) 'x${i + 1}'];
        final text = switch (sol.status) {
          LinearStatus.unique => [
            for (var i = 0; i < n; i++)
              '${labels[i]} = ${_formatValue(sol.x![i])}',
          ].join('\n'),
          LinearStatus.noSolution => 'No Solution (Inconsistent)',
          LinearStatus.infiniteSolutions => 'Infinite Solutions (Dependent)',
        };
        setState(() {
          _eqResultText = text;
          _errorText = null;
          if (sol.status == LinearStatus.unique && sol.x!.isNotEmpty) {
            _lastValue = sol.x!.first;
            _ans = sol.x!.first;
          }
        });
        _recordHistory(
          'solve linear $n×$n',
          sol.x?.map(_formatValue).join(', ') ?? text,
        );
      } else {
        final coeffs = [for (var i = 0; i < _eqCtrls.length; i++) _eqValue(i)];
        final roots = EquationEngine.polynomialRoots(coeffs);
        final text = [
          for (var i = 0; i < roots.length; i++)
            'x${i + 1} = ${roots[i].toRectString()}',
        ].join('\n');
        setState(() {
          _eqResultText = text;
          _errorText = null;
          final firstReal = roots.where((r) => r.isReal).toList();
          if (firstReal.isNotEmpty) {
            _lastValue = firstReal.first.re;
            _ans = firstReal.first.re;
          }
        });
        _recordHistory(
          'solve poly deg ${_eqDegree}',
          text.replaceAll('\n', '; '),
        );
      }
    } on FormatException catch (e) {
      setState(() => _errorText = e.message);
    } on MathDomainException catch (e) {
      setState(() => _errorText = e.message);
    } catch (e) {
      setState(() => _errorText = e.toString());
    }
  }

  Widget _eqField(TextEditingController ctrl) {
    return SizedBox(
      width: 54,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _buildEquationEditor(BuildContext context) {
    Widget sizeChips(List<int> sizes, int current, ValueChanged<int> onPick) =>
        Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final d in sizes)
              ChoiceChip(
                label: Text('$d'),
                selected: current == d,
                onSelected: (_) => onPick(d),
              ),
          ],
        );
    Widget headCell(String text, {double w = 54}) => SizedBox(
      width: w,
      child: Center(
        child: Text(
          text,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
      ),
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Linear system')),
                ButtonSegment(value: false, label: Text('Polynomial')),
              ],
              selected: {_eqLinear},
              onSelectionChanged: (s) => setState(() {
                _eqLinear = s.first;
                _rebuildEquationCtrls();
              }),
            ),
            const SizedBox(height: 8),
            if (_eqLinear) ...[
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Unknowns (2-9):  '),
                  sizeChips(
                    const [2, 3, 4, 5, 6, 7, 8, 9],
                    _eqN,
                    (d) => setState(() {
                      _eqN = d;
                      _rebuildEquationCtrls();
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        headCell('', w: 36),
                        for (var j = 0; j < _eqN; j++) headCell('x${j + 1}'),
                        headCell('=', w: 30),
                      ],
                    ),
                    for (var i = 0; i < _eqN; i++)
                      Row(
                        children: [
                          headCell('${i + 1}', w: 36),
                          for (var j = 0; j < _eqN; j++)
                            _eqField(_eqCtrls[i * (_eqN + 1) + j]),
                          SizedBox(
                            width: 30,
                            child: const Center(child: Text('=')),
                          ),
                          _eqField(_eqCtrls[i * (_eqN + 1) + _eqN]),
                        ],
                      ),
                  ],
                ),
              ),
            ] else ...[
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Degree (2-9):  '),
                  sizeChips(
                    const [2, 3, 4, 5, 6, 7, 8, 9],
                    _eqDegree,
                    (d) => setState(() {
                      _eqDegree = d;
                      _rebuildEquationCtrls();
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        for (var k = _eqDegree; k >= 0; k--) headCell('a$k'),
                      ],
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < _eqCtrls.length; i++)
                          _eqField(_eqCtrls[i]),
                      ],
                    ),
                  ],
                ),
              ),
              Text(
                'Coefficients a${_eqDegree} .. a0 (highest first), '
                'all roots incl. complex. Sparse example: degree 9 '
                'needs only a9 = 1 and a0 = -1 for x^9 - 1 = 0.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.science_outlined),
              label: const Text('Solve  (=)'),
              onPressed: _solveEquation,
            ),
            if (_eqResultText != null) ...[
              const SizedBox(height: 8),
              SelectableText(
                _eqResultText!,
                style: const TextStyle(fontSize: 16, height: 1.4),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Graph mode (§2.2-G).
  // -------------------------------------------------------------------------

  Widget _buildGraphSetup(BuildContext context) {
    Widget fnField(String label, TextEditingController ctrl, Color color) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            labelText: label,
            labelStyle: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
          onSubmitted: (_) => setState(() => _graphDrawn = true),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          fnField('f(X) =', _fCtrl, Colors.redAccent),
          fnField('g(X) =', _gCtrl, Colors.blueAccent),
          fnField('h(X) = (optional)', _hCtrl, Colors.green),
          if (_traceText != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Trace: $_traceText',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.show_chart),
                  label: const Text('DRAW'),
                  onPressed: () => setState(() => _graphDrawn = true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.center_focus_strong),
                  label: const Text('Centre (0, 0)'),
                  onPressed: () => setState(() => _graphResetToken++),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Pinch to zoom, drag to pan, tap to trace. '
            'Red dots = roots, purple diamonds = intersections. '
            'Grid spacing auto (1 unit near default view).',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_graphDrawn)
            TextButton(
              onPressed: () => setState(() => _graphDrawn = false),
              child: const Text('Back to setup'),
            ),
        ],
      ),
    );
  }

  Widget _buildGraphCanvas(BuildContext context) {
    final functions = <GraphFunctionSpec>[
      if (_fCtrl.text.trim().isNotEmpty)
        GraphFunctionSpec(_fCtrl.text.trim(), Colors.redAccent),
      if (_gCtrl.text.trim().isNotEmpty)
        GraphFunctionSpec(_gCtrl.text.trim(), Colors.blueAccent),
      if (_hCtrl.text.trim().isNotEmpty)
        GraphFunctionSpec(_hCtrl.text.trim(), Colors.green),
    ];
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      clipBehavior: Clip.antiAlias,
      child: GraphCanvas(
        functions: functions,
        angleUnit: _angle,
        viewResetToken: _graphResetToken,
        onTrace: (x, y) => setState(() {
          _traceText =
              '(${_formatValue(x)}, ${y == null ? 'undefined' : _formatValue(y)})';
        }),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // History tape + drawer pages (§1.1).
  // -------------------------------------------------------------------------

  Widget _buildHistoryTape(BuildContext context, {int limit = 30}) {
    final entries = _storage.history.take(limit).toList();
    if (entries.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('No history yet. Evaluate an expression with =.'),
        ),
      );
    }
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text(
              'History',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          for (final h in entries)
            ListTile(
              dense: true,
              title: Text(
                h.expression,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              subtitle: Text(
                '= ${h.result}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              trailing: Text(
                _historyTime(h.timestamp),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              onTap: () => _insertHistoryEntry(context, h),
            ),
        ],
      ),
    );
  }

  String _historyTime(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}';
  }

  void _insertHistoryEntry(BuildContext context, HistoryEntry entry) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Insert into editor'),
        children: [
          ListTile(
            title: const Text('Expression'),
            subtitle: Text(entry.expression),
            onTap: () {
              Navigator.of(dialogContext).pop();
              setState(() {
                _expr = entry.expression;
                _cursor = _expr.length;
                _resultText = null;
                _errorText = null;
              });
            },
          ),
          ListTile(
            title: const Text('Result'),
            subtitle: Text(entry.result),
            onTap: () {
              Navigator.of(dialogContext).pop();
              setState(() {
                _expr = entry.result.replaceAll(',', '');
                _cursor = _expr.length;
                _resultText = null;
                _errorText = null;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _pageScaffold(String title, Widget body, {List<Widget>? actions}) {
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      body: body,
    );
  }

  Widget _buildSettingsPage() {
    return StatefulBuilder(
      builder: (pageContext, setLocal) => _pageScaffold(
        'Settings',
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Theme', style: TextStyle(fontWeight: FontWeight.w700)),
            RadioListTile<bool>(
              title: const Text('Matte Dark'),
              value: true,
              groupValue: widget.dark,
              onChanged: (v) {
                if (v != null) {
                  widget.onDarkChanged(v);
                  setLocal(() {});
                }
              },
            ),
            RadioListTile<bool>(
              title: const Text('Crisp Daylight'),
              value: false,
              groupValue: widget.dark,
              onChanged: (v) {
                if (v != null) {
                  widget.onDarkChanged(v);
                  setLocal(() {});
                }
              },
            ),
            const Divider(),
            const Text(
              'Decimal places',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            DropdownButton<int>(
              value: _decimals,
              isExpanded: true,
              items: [
                const DropdownMenuItem(value: -1, child: Text('Float')),
                for (var d = 0; d <= 12; d++)
                  DropdownMenuItem(value: d, child: Text('$d')),
              ],
              onChanged: (v) => setLocal(() {
                _decimals = v!;
                _saveSettings();
              }),
            ),
            SwitchListTile(
              title: const Text('Thousands separator'),
              value: _thousands,
              onChanged: (v) => setLocal(() {
                _thousands = v;
                _saveSettings();
              }),
            ),
            SwitchListTile(
              title: const Text('Haptic feedback'),
              value: _haptics,
              onChanged: (v) => setLocal(() {
                _haptics = v;
                _saveSettings();
              }),
            ),
            const Divider(),
            const Text(
              'Default angle unit',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            DropdownButton<AngleUnit>(
              value: _angle,
              isExpanded: true,
              items: [
                for (final a in AngleUnit.values)
                  DropdownMenuItem(value: a, child: Text(a.label)),
              ],
              onChanged: (v) => setLocal(() {
                _angle = v!;
                _saveSettings();
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryPage() {
    return StatefulBuilder(
      builder: (pageContext, setLocal) => _pageScaffold(
        'History',
        Column(
          children: [
            Expanded(
              child: _storage.history.isEmpty
                  ? const Center(child: Text('No history yet.'))
                  : ListView(
                      children: [
                        for (final h in _storage.history)
                          ListTile(
                            title: Text(
                              h.expression,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                            subtitle: Text('= ${h.result}'),
                            trailing: Text(_historyTime(h.timestamp)),
                            onTap: () {
                              setState(() {
                                _expr = h.expression;
                                _cursor = _expr.length;
                                _resultText = null;
                                _errorText = null;
                              });
                              Navigator.of(pageContext).pop();
                            },
                          ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: const Text('Clear history'),
                onPressed: _storage.history.isEmpty
                    ? null
                    : () async {
                        await _storage.clearHistory();
                        setLocal(() {});
                        setState(() {});
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScenariosPage() {
    final nameCtrl = TextEditingController();
    final importCtrl = TextEditingController();
    return StatefulBuilder(
      builder: (pageContext, setLocal) => _pageScaffold(
        'Saved Scenarios',
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Scenario name'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.save),
              label: const Text('Save current state'),
              onPressed: () async {
                final name = nameCtrl.text.trim().isEmpty
                    ? 'Scenario ${_storage.scenarios.length + 1}'
                    : nameCtrl.text.trim();
                await _storage.saveScenario(
                  SavedScenario(
                    name: name,
                    mode: _mode.name,
                    data: {
                      'expression': _expr,
                      'angle': _angle.label,
                      'memory': _memory,
                      'graphF': _fCtrl.text,
                      'graphG': _gCtrl.text,
                    },
                    savedAt: DateTime.now(),
                  ),
                );
                setLocal(() {});
              },
            ),
            const Divider(),
            if (_storage.scenarios.isEmpty)
              const Text('No saved scenarios.')
            else
              for (final sc in _storage.scenarios.values)
                ListTile(
                  title: Text(sc.name),
                  subtitle: Text('${sc.mode} · ${sc.data['expression'] ?? ''}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await _storage.deleteScenario(sc.name);
                      setLocal(() {});
                    },
                  ),
                  onTap: () {
                    setState(() {
                      _expr = (sc.data['expression'] as String?) ?? '';
                      _cursor = _expr.length;
                      final modeName = sc.mode;
                      for (final m in AppMode.values) {
                        if (m.name == modeName) _mode = m;
                      }
                    });
                    Navigator.of(pageContext).pop();
                  },
                ),
            const Divider(),
            const Text(
              'Import / Export JSON (local only)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.upload),
              label: const Text('Export state JSON'),
              onPressed: () {
                showDialog<void>(
                  context: pageContext,
                  builder: (d) => AlertDialog(
                    title: const Text('Export'),
                    content: SizedBox(
                      width: 480,
                      child: SingleChildScrollView(
                        child: SelectableText(
                          _storage.exportJson(),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(d).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: importCtrl,
              maxLines: 6,
              decoration: const InputDecoration(labelText: 'Paste state JSON'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('Import'),
              onPressed: () async {
                final ok = _storage.importJson(importCtrl.text);
                if (ok) {
                  _memory.addAll(_storage.memory);
                  _loadSettings();
                  setState(() {});
                }
                if (pageContext.mounted) {
                  ScaffoldMessenger.of(pageContext).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok ? 'Import complete' : 'Import failed: invalid JSON',
                      ),
                    ),
                  );
                }
                setLocal(() {});
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHelpPage() {
    const text = '''
Modes (MODE key or Cmd+1..8):
• Scientific — full trig/hyperbolic/log keypad, DEG/RAD/GRA.
• Basic — large everyday arithmetic keys.
• Complex — REC (a+bi) / POL (r∠θ); keys i, ∠, arg.
• Base In — DEC/BIN/OCT/HEX with AND/OR/XOR/NOT/<< />>.
• Matrix — MatA/B/C up to 4×4: dim, data, det, inv, trn.
• Equation — linear systems (2–4 unknowns), polynomials (deg 2–4).
• Graph — f/g/h(X) with DRAW, pan/pinch, roots & intersections.
• Finance — DCA/SIP, Drawdown, XIRR + periodic IRR, Loan/EMI, plus Tools: TVM solver, compound savings, NPV, Retirement/FIRE, Bond pricing, and user-defined global tax brackets. Amounts render in your selected currency (top pill in Finance).

Keys:
• SHIFT (gold) — single-shot secondary legends; double-tap locks.
• DRG — cycle DEG→RAD→GRA; SHIFT converts the displayed angle.
• SHIFT+HYP — FRAC exact fraction display (e.g. 0.375 → 3/8).
• MR/MS/M+ — memory; SHIFT opens the M1–M4 picker.
• D-Pad + OK — move cursor, scroll history, confirm/solve.

Syntax: implicit multiplication (2π, 3(4+5)), nPr/nCr,
factorial/Gamma (!), % , ^, nroot, logn(base,value), √/∛,
Ans, M1–M4, constants via SHIFT+0, unit converter via SHIFT+3.
Everything computes offline on-device; nothing leaves the app.
''';
    return _pageScaffold(
      'Help',
      const SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: SelectableText(text, style: TextStyle(height: 1.5)),
      ),
    );
  }

  Widget _buildAboutPage() {
    return _pageScaffold(
      'About',
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'SciFin Calc 1.0.0',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 8),
          Text(
            'Offline global scientific and financial calculator for '
            'personal and corporate finance, with multi-currency '
            'formatting, for Android (ARM64) and macOS (Apple Silicon).',
          ),
          SizedBox(height: 12),
          Text(
            'Zero-permission attestation',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            'This build declares zero Android permissions, makes zero '
            'network calls, uses no telemetry, and fetches no external '
            'fonts or assets. The macOS app runs inside the App Sandbox '
            'with user-selected file access only. All history, '
            'scenarios and settings stay in a local JSON file.',
          ),
        ],
      ),
    );
  }
}
