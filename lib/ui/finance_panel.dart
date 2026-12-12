import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/finance/finance_engine.dart';

/// Finance mode body (FIN_GLOBAL_SPEC.md §1): pinned sub-tabs
/// DCA / SIP | Drawdown | XIRR | Loan / EMI, a Tools selector
/// (TVM, Compound Savings, NPV, Retirement/FIRE, Bond, Global Tax)
/// and a quick currency pill. All amounts render in the selected
/// [FinancePanel] currency preset and grouping mode.
class FinancePanel extends StatefulWidget {
  const FinancePanel({
    super.key,
    this.seed = const <String, double>{},
    this.seedNonce = 0,
    required this.currencyCode,
    required this.groupingMode,
    required this.onPreferencesChanged,
    this.onSnapshotChanged,
  });

  /// Cross-mode injected values (`→ DCA`, `→ Drawdown`, `→ XIRR`, `→ TVM`).
  final Map<String, double> seed;
  final int seedNonce;

  final String currencyCode;
  final GroupingMode groupingMode;
  final void Function(String code, GroupingMode grouping) onPreferencesChanged;

  /// Lifts every result to the shell for the wide Results dashboard.
  final ValueChanged<FinanceSnapshot>? onSnapshotChanged;

  @override
  State<FinancePanel> createState() => _FinancePanelState();
}

enum _FinTab { dca, drawdown, xirr, loan }

class _FinancePanelState extends State<FinancePanel> {
  _FinTab _tab = _FinTab.dca;
  String? _tool;

  static const List<String> _tools = [
    'TVM Solver',
    'Compound Savings',
    'NPV & Capital Budgeting',
    'Retirement / FIRE',
    'Bond Yield & Pricing',
    'Global Tax',
  ];

  final Map<String, TextEditingController> _ctrls = {};
  TextEditingController _ctrl(String key, String initial) =>
      _ctrls.putIfAbsent(key, () => TextEditingController(text: initial));

  String? _error;
  List<String> _resultLines = const [];
  List<String> _scheduleLines = const [];
  List<({String label, String value, String? pill})> _kpis = const [];
  List<double> _chartValues = const [];
  Color _chartColor = Colors.teal;

  DcaTiming _dcaTiming = DcaTiming.beginningOfPeriod;
  DcaStepUpMode _stepUpMode = DcaStepUpMode.none;
  DrawdownTiming _ddTiming = DrawdownTiming.endOfPeriod;
  LoanPrepaymentMode _loanMode = LoanPrepaymentMode.reduceTenure;
  bool _adjustInflation = false;
  bool _stepUpEnabled = false;
  bool _tvmBegin = false;
  CompoundingFrequency _compFrequency = CompoundingFrequency.monthly;
  SavingsTiming _savingsTiming = SavingsTiming.endOfMonth;
  int _bondFreq = 2;
  bool _bondYieldMode = false;

  final List<(TextEditingController, TextEditingController)> _xirrRows = [];

  CurrencyPreset get _preset => currencyByCode(widget.currencyCode);
  int get _decimals => _preset.decimals;
  GroupingMode get _grouping => widget.groupingMode;

  @override
  void initState() {
    super.initState();
    _ctrl('dca.monthly', '500');
    _ctrl('dca.rate', '12');
    _ctrl('dca.years', '10');
    _ctrl('dca.stepUp', '10');
    _ctrl('dca.inflation', '3');
    _ctrl('dd.corpus', '250000');
    _ctrl('dd.withdrawal', '2500');
    _ctrl('dd.rate', '8');
    _ctrl('dd.years', '30');
    _ctrl('dd.hike', '0');
    _ctrl('loan.principal', '300000');
    _ctrl('loan.rate', '6.5');
    _ctrl('loan.payments', '360');
    _ctrl('loan.extra', '0');
    _ctrl('loan.annualExtra', '0');
    _ctrl('loan.oneTime', '0');
    _ctrl('loan.oneTimePeriod', '12');
    _ctrl('xirr.paste', '');
    _ctrl('xirr.dcaStart', '2025-01-01');
    _ctrl('xirr.dcaEnd', '2025-12-01');
    _ctrl('xirr.dcaDay', '1');
    _ctrl('xirr.dcaMonthly', '10000');
    _ctrl('xirr.redemption', '2026-01-01');
    _ctrl('xirr.currentValue', '128000');
    _ctrl('irr.flows', '-10000, 3000, 4000, 5000, 6000');
    _ctrl('tvm.n', '360');
    _ctrl('tvm.iy', '6.5');
    _ctrl('tvm.pv', '250000');
    _ctrl('tvm.pmt', '');
    _ctrl('tvm.fv', '0');
    _ctrl('tvm.py', '12');
    _ctrl('tvm.cy', '12');
    _ctrl('comp.lump', '10000');
    _ctrl('comp.monthly', '200');
    _ctrl('comp.rate', '7');
    _ctrl('comp.years', '10');
    _ctrl('npv.outlay', '100000');
    _ctrl('npv.rate', '10');
    _ctrl('npv.flows', '30000, 40000, 50000, 20000');
    _ctrl('fire.spending', '60000');
    _ctrl('fire.swr', '4');
    _ctrl('fire.current', '200000');
    _ctrl('fire.contrib', '12000');
    _ctrl('fire.return', '7');
    _ctrl('fire.inflation', '0');
    _ctrl('fire.years', '25');
    _ctrl('bond.face', '1000');
    _ctrl('bond.coupon', '5');
    _ctrl('bond.years', '10');
    _ctrl('bond.ytm', '4');
    _ctrl('bond.price', '1081.76');
    _ctrl('tax.income', '85000');
    _ctrl('tax.brackets', '10000:10, 40000:20, 100000:30, inf:40');
    _ctrl('cg.sale', '50000');
    _ctrl('cg.cost', '30000');
    _ctrl('cg.holdingYears', '0.5');
    _ctrl('cg.shortRate', '20');
    _ctrl('cg.longRate', '15');
    _ctrl('cg.threshold', '1');
    _ctrl('cg.exemption', '0');
    for (var i = 0; i < 3; i++) {
      _xirrRows.add((TextEditingController(), TextEditingController()));
    }
    _applySeed(widget.seed);
  }

  @override
  void didUpdateWidget(FinancePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seedNonce != widget.seedNonce) {
      _applySeed(widget.seed);
    }
  }

  void _applySeed(Map<String, double> seed) {
    final dca = seed['dcaMonthly'];
    if (dca != null) {
      _tab = _FinTab.dca;
      _tool = null;
      _ctrls['dca.monthly']?.text = _numText(dca);
    }
    final dd = seed['drawdownCorpus'];
    if (dd != null) {
      _tab = _FinTab.drawdown;
      _tool = null;
      _ctrls['dd.corpus']?.text = _numText(dd);
    }
    final xirrAmt = seed['xirrAmount'];
    if (xirrAmt != null) {
      _tab = _FinTab.xirr;
      _tool = null;
      _ctrls['xirr.currentValue']?.text = _numText(xirrAmt.abs());
    }
    final tvmPv = seed['tvmPv'];
    if (tvmPv != null) {
      _tool = 'TVM Solver';
      _ctrls['tvm.pv']?.text = _numText(tvmPv);
    }
  }

  String _numText(double v) =>
      v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    for (final (d, a) in _xirrRows) {
      d.dispose();
      a.dispose();
    }
    super.dispose();
  }

  double _num(String key) {
    final text = _ctrls[key]?.text ?? '';
    final value = double.tryParse(text.replaceAll(',', '').trim());
    if (value == null) throw FormatException('Invalid number: "$text"');
    return value;
  }

  double? _numOrNull(String key) {
    final text = (_ctrls[key]?.text ?? '').trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text.replaceAll(',', ''));
    if (value == null) throw FormatException('Invalid number: "$text"');
    return value;
  }

  int _int(String key) => _num(key).round();

  void _setResult(
    List<String> lines, {
    List<String> schedule = const [],
    List<double> chart = const [],
    Color chartColor = Colors.teal,
    List<({String label, String value, String? pill})> kpis = const [],
    List<double>? chartInvested,
  }) {
    setState(() {
      _error = null;
      _resultLines = lines;
      _scheduleLines = schedule;
      _chartValues = chart;
      _chartColor = chartColor;
      _kpis = kpis;
    });
    widget.onSnapshotChanged?.call(
      FinanceSnapshot(
        kpis: kpis,
        resultLines: lines,
        scheduleLines: schedule,
        chartValues: chart,
        chartInvested: chartInvested,
        chartColor: chartColor,
        decimals: _decimals,
        groupingMode: _grouping,
        currencyCode: _preset.code,
      ),
    );
  }

  /// Live recalculation while typing: intermediate partial input
  /// ("" / "12.") keeps the last good result instead of flashing errors.
  void _runLive(void Function() body) {
    try {
      body();
    } catch (_) {
      // Keep last results; the Calculate button surfaces real errors.
    }
  }

  void _run(void Function() body) {
    try {
      body();
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _resultLines = const [];
        _scheduleLines = const [];
        _chartValues = const [];
        _kpis = const [];
      });
      widget.onSnapshotChanged?.call(const FinanceSnapshot());
    }
  }

  String _money(double v) => formatCurrency(v, _preset, grouping: _grouping);
  String _money0(double v) => formatCurrency(
    v,
    CurrencyPreset(_preset.code, _preset.symbol, _preset.name, 0),
    grouping: _grouping,
  );
  String _short(double v) => currencyShorthand(v, _preset);

  Widget _pill(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );

  // -------------------------------------------------------------------------
  // Chrome: currency pill + tabs + tools selector + result area.
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          child: Row(
            children: [
              PopupMenuButton<String>(
                initialValue: _preset.code,
                onSelected: (code) =>
                    widget.onPreferencesChanged(code, _grouping),
                itemBuilder: (_) => [
                  for (final p in kCurrencyPresets)
                    PopupMenuItem(
                      value: p.code,
                      child: Text('${p.symbol} ${p.code}'),
                    ),
                ],
                child: _pill('${_preset.symbol} ${_preset.code} ▾'),
              ),
              const SizedBox(width: 4),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => widget.onPreferencesChanged(
                  _preset.code,
                  _grouping == GroupingMode.international
                      ? GroupingMode.southAsian
                      : GroupingMode.international,
                ),
                child: _pill(
                  _grouping == GroupingMode.international
                      ? '1,000,000'
                      : '10,00,000',
                ),
              ),
              const Spacer(),
              Flexible(
                child: PopupMenuButton<String>(
                  initialValue: _tool,
                  onSelected: (v) => setState(() => _tool = v),
                  itemBuilder: (_) => [
                    for (final name in _tools)
                      PopupMenuItem(value: name, child: Text(name)),
                  ],
                  child: _pill(_tool ?? 'Tools ▾'),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: SegmentedButton<_FinTab>(
            style: const ButtonStyle(
              textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12)),
            ),
            segments: const [
              ButtonSegment(value: _FinTab.dca, label: Text('DCA / SIP')),
              ButtonSegment(value: _FinTab.drawdown, label: Text('Drawdown')),
              ButtonSegment(value: _FinTab.xirr, label: Text('XIRR')),
              ButtonSegment(value: _FinTab.loan, label: Text('Loan / EMI')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() {
              _tab = s.first;
              _tool = null;
            }),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: _tool != null ? _buildTool(_tool!) : _buildTab(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                _errorCard(_error!),
              ],
              if (_resultLines.isNotEmpty) ...[
                const SizedBox(height: 10),
                _resultCard(),
              ],
              if (_kpis.isNotEmpty) ...[
                const SizedBox(height: 10),
                FinanceKpiGrid(kpis: _kpis),
              ],
              if (_chartValues.length > 1) ...[
                const SizedBox(height: 10),
                FinanceChart(
                  values: _chartValues,
                  color: _chartColor,
                  decimals: _decimals,
                  groupingMode: _grouping,
                  currencyCode: _preset.code,
                  height: 170,
                ),
              ],
              if (_scheduleLines.isNotEmpty) ...[
                const SizedBox(height: 10),
                FinanceScheduleTable(lines: _scheduleLines),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _errorCard(String message) => Card(
    color: Colors.red.withValues(alpha: 0.12),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        message,
        style: const TextStyle(
          color: Colors.redAccent,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );

  Widget _resultCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: SelectableText(
        _resultLines.join('\n'),
        style: const TextStyle(fontSize: 14, height: 1.45),
      ),
    ),
  );

  Widget _field(
    String label,
    String ctrlKey, {
    String? hint,
    String? unit,
    double? step,
    VoidCallback? onChanged,
  }) {
    final field = TextField(
      controller: _ctrls[ctrlKey],
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixText: unit,
      ),
      onChanged: onChanged == null ? null : (_) => onChanged(),
    );
    if (step == null) {
      return Padding(padding: const EdgeInsets.only(bottom: 14), child: field);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(child: field),
          IconButton(
            icon: const Icon(Icons.remove),
            tooltip: 'Decrease',
            onPressed: () {
              _stepFieldValue(ctrlKey, -step);
              onChanged?.call();
            },
          ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Increase',
            onPressed: () {
              _stepFieldValue(ctrlKey, step);
              onChanged?.call();
            },
          ),
        ],
      ),
    );
  }

  void _stepFieldValue(String ctrlKey, double delta) {
    final ctrl = _ctrls[ctrlKey];
    if (ctrl == null) return;
    final cur = double.tryParse(ctrl.text.replaceAll(',', '').trim()) ?? 0;
    final next = cur + delta;
    final text = next == next.truncateToDouble() && next.abs() < 1e15
        ? next.toInt().toString()
        : next
              .toStringAsFixed(4)
              .replaceAll(RegExp(r'0+$'), '')
              .replaceAll(RegExp(r'\.$'), '');
    ctrl.text = text;
    ctrl.selection = TextSelection.collapsed(offset: text.length);
  }

  /// Begin / End segmented timing toggle.
  Widget _timingSwitch<T>(
    T current,
    T beginValue,
    T endValue,
    ValueChanged<T> onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SegmentedButton<T>(
        style: const ButtonStyle(
          textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12)),
        ),
        segments: [
          ButtonSegment(value: beginValue, label: const Text('Begin')),
          ButtonSegment(value: endValue, label: const Text('End')),
        ],
        selected: {current},
        onSelectionChanged: (s) => onChanged(s.first),
      ),
    );
  }

  Widget _calcButton(String label, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: FilledButton(onPressed: onPressed, child: Text(label)),
  );

  Widget _buildTab() => switch (_tab) {
    _FinTab.dca => _buildDca(),
    _FinTab.drawdown => _buildDrawdown(),
    _FinTab.xirr => _buildXirr(),
    _FinTab.loan => _buildLoan(),
  };

  Widget _buildTool(String name) => switch (name) {
    'TVM Solver' => _buildTvm(),
    'Compound Savings' => _buildCompound(),
    'NPV & Capital Budgeting' => _buildNpv(),
    'Retirement / FIRE' => _buildFire(),
    'Bond Yield & Pricing' => _buildBond(),
    'Global Tax' => _buildGlobalTax(),
    _ => const Text('Unknown tool'),
  };
  // -------------------------------------------------------------------------
  // DCA / SIP
  // -------------------------------------------------------------------------

  Widget _buildDca() {
    _ctrl('dca.monthly', '500');
    _ctrl('dca.rate', '12');
    _ctrl('dca.years', '10');
    _ctrl('dca.stepUp', '10');
    _ctrl('dca.inflation', '3');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          'Periodic investment / month',
          'dca.monthly',
          unit: '${_preset.symbol}/mo',
          step: 100,
          onChanged: () => _runLive(_computeDca),
        ),
        _field(
          'Expected return (% p.a.)',
          'dca.rate',
          unit: '% p.a.',
          step: 0.5,
          onChanged: () => _runLive(_computeDca),
        ),
        _field(
          'Tenure (years)',
          'dca.years',
          unit: 'yrs',
          step: 1,
          onChanged: () => _runLive(_computeDca),
        ),
        _timingSwitch<DcaTiming>(
          _dcaTiming,
          DcaTiming.beginningOfPeriod,
          DcaTiming.endOfPeriod,
          (v) {
            setState(() => _dcaTiming = v);
            _runLive(_computeDca);
          },
        ),
        SwitchListTile(
          title: const Text('Annual step-up'),
          value: _stepUpEnabled,
          onChanged: (v) {
            setState(() {
              _stepUpEnabled = v;
              if (v && _stepUpMode == DcaStepUpMode.none) {
                _stepUpMode = DcaStepUpMode.percentage;
              }
            });
            _runLive(_computeDca);
          },
        ),
        if (_stepUpEnabled) ...[
          DropdownButton<DcaStepUpMode>(
            value: _stepUpMode == DcaStepUpMode.none
                ? DcaStepUpMode.percentage
                : _stepUpMode,
            isExpanded: true,
            items: const [
              DropdownMenuItem(
                value: DcaStepUpMode.percentage,
                child: Text('Step-up (% per year)'),
              ),
              DropdownMenuItem(
                value: DcaStepUpMode.fixedAmount,
                child: Text('Step-up (fixed amount)'),
              ),
            ],
            onChanged: (v) {
              setState(() => _stepUpMode = v!);
              _runLive(_computeDca);
            },
          ),
          const SizedBox(height: 10),
        ],
        if (_stepUpEnabled)
          _field(
            'Step-up value',
            'dca.stepUp',
            unit: _stepUpMode == DcaStepUpMode.fixedAmount
                ? _preset.symbol
                : '% p.a.',
            step: _stepUpMode == DcaStepUpMode.fixedAmount ? 100 : 1,
            onChanged: () => _runLive(_computeDca),
          ),
        SwitchListTile(
          title: const Text('Adjust for inflation'),
          value: _adjustInflation,
          onChanged: (v) {
            setState(() => _adjustInflation = v);
            _runLive(_computeDca);
          },
        ),
        if (_adjustInflation)
          _field(
            'Inflation (% p.a.)',
            'dca.inflation',
            unit: '% p.a.',
            step: 0.5,
            onChanged: () => _runLive(_computeDca),
          ),
        _calcButton('Calculate DCA / SIP', _calculateDca),
      ],
    );
  }

  void _computeDca() {
    final result = DcaSipEngine.calculate(
      DcaSipInput(
        periodicInvestment: _num('dca.monthly'),
        annualReturnRate: _num('dca.rate'),
        tenureYears: _int('dca.years'),
        stepUpMode: _stepUpEnabled ? _stepUpMode : DcaStepUpMode.none,
        stepUpValue: (!_stepUpEnabled || _stepUpMode == DcaStepUpMode.none)
            ? 0
            : _num('dca.stepUp'),
        timing: _dcaTiming,
        adjustForInflation: _adjustInflation,
        inflationRate: _num('dca.inflation'),
      ),
    );
    var cumInvested = 0.0;
    final investedSeries = <double>[];
    for (final r in result.schedule) {
      cumInvested += r.annualInvested;
      investedSeries.add(cumInvested);
    }
    _setResult(
      [
        'Total invested: ${_money(result.totalInvested)}',
        'Wealth gain: ${_money(result.wealthGain)}',
        'Nominal maturity: ${_money(result.maturityValue)} (${_short(result.maturityValue)})',
        if (_adjustInflation)
          'Real (inflation-adj.): ${_money(result.realValue)}',
      ],
      schedule: [
        'Yr  Monthly    Invested   Interest   Closing',
        for (final r in result.schedule)
          '${r.year.toString().padLeft(2)}  ${_money0(r.monthlySip).padLeft(13)} ${_money0(r.annualInvested).padLeft(12)} ${_money0(r.interestEarned).padLeft(11)} ${_money0(r.closingBalance).padLeft(12)}',
      ],
      chart: [for (final r in result.schedule) r.closingBalance],
      chartColor: Colors.teal,
      chartInvested: investedSeries,
      kpis: [
        (
          label: 'Total Invested',
          value: _money(result.totalInvested),
          pill: _short(result.totalInvested),
        ),
        (
          label: 'Total Gain',
          value: _money(result.wealthGain),
          pill: _short(result.wealthGain),
        ),
        (
          label: 'Nominal Maturity',
          value: _money(result.maturityValue),
          pill: _short(result.maturityValue),
        ),
        (
          label: 'Real Value',
          value: _money(result.realValue),
          pill: _short(result.realValue),
        ),
      ],
    );
  }

  void _calculateDca() => _run(_computeDca);

  // -------------------------------------------------------------------------
  // Drawdown
  // -------------------------------------------------------------------------

  Widget _buildDrawdown() {
    _ctrl('dd.corpus', '250000');
    _ctrl('dd.withdrawal', '2500');
    _ctrl('dd.rate', '8');
    _ctrl('dd.years', '30');
    _ctrl('dd.hike', '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          'Initial corpus',
          'dd.corpus',
          unit: _preset.symbol,
          step: 10000,
          onChanged: () => _runLive(_computeDrawdown),
        ),
        _field(
          'Monthly withdrawal',
          'dd.withdrawal',
          unit: '${_preset.symbol}/mo',
          step: 100,
          onChanged: () => _runLive(_computeDrawdown),
        ),
        _field(
          'Expected return (% p.a.)',
          'dd.rate',
          unit: '% p.a.',
          step: 0.5,
          onChanged: () => _runLive(_computeDrawdown),
        ),
        _field(
          'Tenure (years)',
          'dd.years',
          unit: 'yrs',
          step: 1,
          onChanged: () => _runLive(_computeDrawdown),
        ),
        _field(
          'Annual withdrawal hike (%)',
          'dd.hike',
          unit: '% p.a.',
          step: 0.5,
          onChanged: () => _runLive(_computeDrawdown),
        ),
        _timingSwitch<DrawdownTiming>(
          _ddTiming,
          DrawdownTiming.beginningOfPeriod,
          DrawdownTiming.endOfPeriod,
          (v) {
            setState(() => _ddTiming = v);
            _runLive(_computeDrawdown);
          },
        ),
        _calcButton('Calculate Drawdown', _calculateDrawdown),
      ],
    );
  }

  void _computeDrawdown() {
    final result = DrawdownEngine.calculate(
      DrawdownInput(
        initialCorpus: _num('dd.corpus'),
        monthlyWithdrawal: _num('dd.withdrawal'),
        annualReturnRate: _num('dd.rate'),
        tenureYears: _int('dd.years'),
        annualHikePct: _num('dd.hike'),
        timing: _ddTiming,
      ),
    );
    _setResult(
      [
        'Status: ${result.depletionStatus}',
        'Total withdrawn: ${_money(result.totalWithdrawn)}',
        'Final corpus: ${_money(result.finalCorpus)}',
        'Total return earned: ${_money(result.totalReturnEarned)}',
      ],
      schedule: [
        'Yr  Opening      Withdrawn  Interest   Closing',
        for (final r in result.yearlySchedule)
          '${r.year.toString().padLeft(2)}  ${_money0(r.opening).padLeft(13)} ${_money0(r.withdrawn).padLeft(11)} ${_money0(r.interestEarned).padLeft(10)} ${_money0(r.closing).padLeft(12)}',
      ],
      chart: [for (final r in result.yearlySchedule) r.closing],
      chartColor: Colors.deepOrange,
      kpis: [
        (
          label: 'Total Withdrawn',
          value: _money(result.totalWithdrawn),
          pill: _short(result.totalWithdrawn),
        ),
        (
          label: 'Total Return',
          value: _money(result.totalReturnEarned),
          pill: _short(result.totalReturnEarned),
        ),
        (
          label: 'Final Corpus',
          value: _money(result.finalCorpus),
          pill: _short(result.finalCorpus),
        ),
        (label: 'Status', value: result.depletionStatus, pill: null),
      ],
    );
  }

  void _calculateDrawdown() => _run(_computeDrawdown);
  // -------------------------------------------------------------------------
  // XIRR + periodic IRR
  // -------------------------------------------------------------------------

  Widget _buildXirr() {
    _ctrl('xirr.paste', '');
    _ctrl('xirr.dcaStart', '2025-01-01');
    _ctrl('xirr.dcaEnd', '2025-12-01');
    _ctrl('xirr.dcaDay', '1');
    _ctrl('xirr.dcaMonthly', '10000');
    _ctrl('xirr.redemption', '2026-01-01');
    _ctrl('xirr.currentValue', '128000');
    _ctrl('irr.flows', '-10000, 3000, 4000, 5000, 6000');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Cash flows (outflow negative, inflow positive)',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < _xirrRows.length; i++)
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.only(right: 6, bottom: 6),
                  child: TextField(
                    controller: _xirrRows[i].$1,
                    decoration: const InputDecoration(
                      labelText: 'Date (YYYY-MM-DD)',
                    ),
                    onChanged: (_) => _runLive(() => _showXirr(_rowsToFlows())),
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: TextField(
                    controller: _xirrRows[i].$2,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Amount'),
                    onChanged: (_) => _runLive(() => _showXirr(_rowsToFlows())),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  setState(() {
                    _xirrRows[i].$1.dispose();
                    _xirrRows[i].$2.dispose();
                    _xirrRows.removeAt(i);
                  });
                  _runLive(() => _showXirr(_rowsToFlows()));
                },
              ),
            ],
          ),
        TextButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Add row'),
          onPressed: () {
            setState(
              () => _xirrRows.add((
                TextEditingController(),
                TextEditingController(),
              )),
            );
            _runLive(() => _showXirr(_rowsToFlows()));
          },
        ),
        _calcButton('Calculate XIRR', _calculateXirr),
        const Divider(),
        const Text(
          'Paste two-column (Date, Amount) lines',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        TextField(
          controller: _ctrls['xirr.paste'],
          onChanged: (_) => _runLive(_computeXirrFromPaste),
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: '2025-01-01\t-10000\n15/01/2025\t50,000',
          ),
        ),
        _calcButton('Parse & calculate', _calculateXirrFromPaste),
        const Divider(),
        const Text(
          'Recurring DCA generator',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        _field(
          'Start date',
          'xirr.dcaStart',
          onChanged: () => _runLive(_computeXirrFromDca),
        ),
        _field(
          'End date',
          'xirr.dcaEnd',
          onChanged: () => _runLive(_computeXirrFromDca),
        ),
        _field(
          'Day of month',
          'xirr.dcaDay',
          step: 1,
          onChanged: () => _runLive(_computeXirrFromDca),
        ),
        _field(
          'Monthly amount',
          'xirr.dcaMonthly',
          unit: '${_preset.symbol}/mo',
          step: 100,
          onChanged: () => _runLive(_computeXirrFromDca),
        ),
        _field(
          'Redemption date',
          'xirr.redemption',
          onChanged: () => _runLive(_computeXirrFromDca),
        ),
        _field(
          'Current value',
          'xirr.currentValue',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_computeXirrFromDca),
        ),
        _calcButton('Generate & calculate XIRR', _calculateXirrFromDca),
        const Divider(),
        const Text(
          'Periodic IRR (equal intervals)',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        _field(
          'Cash flows per period (comma separated)',
          'irr.flows',
          onChanged: () => _runLive(_computeIrr),
        ),
        _calcButton('Calculate IRR', _calculateIrr),
      ],
    );
  }

  List<CashFlow> _rowsToFlows() {
    final flows = <CashFlow>[];
    for (final (dateCtrl, amtCtrl) in _xirrRows) {
      final dText = dateCtrl.text.trim();
      final aText = amtCtrl.text.trim();
      if (dText.isEmpty && aText.isEmpty) continue;
      final date = XirrEngine.tryParseDate(dText);
      if (date == null) throw FormatException('Invalid date: "$dText"');
      final amount = double.tryParse(aText.replaceAll(',', ''));
      if (amount == null) throw FormatException('Invalid amount: "$aText"');
      flows.add(CashFlow(date, amount));
    }
    return flows;
  }

  void _showXirr(List<CashFlow> flows) {
    final rate = XirrEngine.xirr(flows);
    final sorted = [...flows]..sort((a, b) => a.date.compareTo(b.date));
    String fmtDate(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    _setResult(
      [
        'XIRR: ${(rate * 100).toStringAsFixed(4)}% p.a.',
        'Cash flows: ${flows.length} (Actual/365, Excel-compatible)',
        'NPV check at XIRR: ${_money(XirrEngine.xnpv(rate, flows))}',
      ],
      schedule: [
        for (final f in sorted)
          '${fmtDate(f.date)}  ${f.amount < 0 ? '-' : '+'}${_money0(f.amount.abs())}',
      ],
      kpis: [
        (
          label: 'XIRR',
          value: '${(rate * 100).toStringAsFixed(4)}%',
          pill: null,
        ),
        (
          label: 'NPV Check',
          value: _money(XirrEngine.xnpv(rate, flows)),
          pill: null,
        ),
        (label: 'Cash Flows', value: '${flows.length}', pill: null),
        (
          label: 'Final Flow',
          value: sorted.isEmpty ? '-' : fmtDate(sorted.last.date),
          pill: null,
        ),
      ],
    );
  }

  void _calculateXirr() => _run(() => _showXirr(_rowsToFlows()));

  void _computeXirrFromPaste() {
    final flows = XirrEngine.parseClipboard(_ctrls['xirr.paste']?.text ?? '');
    if (flows.isEmpty) {
      throw const FormatException('No cash flows could be parsed');
    }
    setState(() {
      for (final (d, a) in _xirrRows) {
        d.dispose();
        a.dispose();
      }
      _xirrRows.clear();
      for (final f in flows) {
        _xirrRows.add((
          TextEditingController(
            text:
                '${f.date.year}-${f.date.month.toString().padLeft(2, '0')}-${f.date.day.toString().padLeft(2, '0')}',
          ),
          TextEditingController(text: _numText(f.amount)),
        ));
      }
    });
    _showXirr(flows);
  }

  void _calculateXirrFromPaste() => _run(_computeXirrFromPaste);

  void _computeXirrFromDca() {
    DateTime parse(String key) {
      final d = XirrEngine.tryParseDate(_ctrls[key]!.text.trim());
      if (d == null) {
        throw FormatException('Invalid date: "${_ctrls[key]!.text}"');
      }
      return d;
    }

    final flows = XirrEngine.generateDcaFlows(
      startDate: parse('xirr.dcaStart'),
      endDate: parse('xirr.dcaEnd'),
      dayOfMonth: _int('xirr.dcaDay'),
      monthlyAmount: _num('xirr.dcaMonthly'),
      redemptionDate: parse('xirr.redemption'),
      currentValue: _num('xirr.currentValue'),
    );
    _showXirr(flows);
  }

  void _calculateXirrFromDca() => _run(_computeXirrFromDca);

  void _computeIrr() {
    final flows = (_ctrls['irr.flows']?.text ?? '')
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .map((s) => double.tryParse(s.replaceAll(',', '')))
        .toList();
    if (flows.any((f) => f == null)) {
      throw const FormatException('Invalid periodic cash flow list');
    }
    final rate = XirrEngine.irr(flows.cast<double>());
    _setResult(
      [
        'IRR: ${(rate * 100).toStringAsFixed(4)}% per period',
        'Periods: ${flows.length} (first flow at t=0)',
      ],
      kpis: [
        (
          label: 'IRR',
          value: '${(rate * 100).toStringAsFixed(4)}%',
          pill: null,
        ),
        (label: 'Periods', value: '${flows.length}', pill: null),
      ],
    );
  }

  void _calculateIrr() => _run(_computeIrr);

  // -------------------------------------------------------------------------
  // Loan / EMI
  // -------------------------------------------------------------------------

  Widget _buildLoan() {
    _ctrl('loan.principal', '300000');
    _ctrl('loan.rate', '6.5');
    _ctrl('loan.payments', '360');
    _ctrl('loan.extra', '0');
    _ctrl('loan.annualExtra', '0');
    _ctrl('loan.oneTime', '0');
    _ctrl('loan.oneTimePeriod', '12');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          'Loan principal',
          'loan.principal',
          unit: _preset.symbol,
          step: 10000,
          onChanged: () => _runLive(_computeLoan),
        ),
        _field(
          'Interest rate (% p.a.)',
          'loan.rate',
          unit: '% p.a.',
          step: 0.25,
          onChanged: () => _runLive(_computeLoan),
        ),
        _field(
          'Payments (months)',
          'loan.payments',
          unit: 'mos',
          step: 12,
          onChanged: () => _runLive(_computeLoan),
        ),
        _field(
          'Extra payment per period',
          'loan.extra',
          unit: '${_preset.symbol}/mo',
          step: 100,
          onChanged: () => _runLive(_computeLoan),
        ),
        _field(
          'Annual extra payment',
          'loan.annualExtra',
          unit: '${_preset.symbol}/yr',
          step: 100,
          onChanged: () => _runLive(_computeLoan),
        ),
        _field(
          'One-time extra payment',
          'loan.oneTime',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_computeLoan),
        ),
        _field(
          'One-time period',
          'loan.oneTimePeriod',
          unit: 'mo',
          step: 1,
          onChanged: () => _runLive(_computeLoan),
        ),
        DropdownButton<LoanPrepaymentMode>(
          value: _loanMode,
          isExpanded: true,
          items: const [
            DropdownMenuItem(
              value: LoanPrepaymentMode.reduceTenure,
              child: Text('Reduce tenure (keep payment)'),
            ),
            DropdownMenuItem(
              value: LoanPrepaymentMode.reduceEmi,
              child: Text('Reduce payment (keep tenure)'),
            ),
          ],
          onChanged: (v) {
            setState(() => _loanMode = v!);
            _runLive(_computeLoan);
          },
        ),
        const SizedBox(height: 10),
        _calcButton('Calculate Loan', _calculateLoan),
      ],
    );
  }

  void _computeLoan() {
    final result = LoanEngine.calculate(
      LoanInput(
        principal: _num('loan.principal'),
        annualRatePct: _num('loan.rate'),
        paymentsCount: _int('loan.payments'),
        extraPerPeriod: _num('loan.extra'),
        annualExtraPayment: _num('loan.annualExtra'),
        oneTimeExtra: _num('loan.oneTime'),
        oneTimePeriod: _int('loan.oneTimePeriod'),
        prepaymentMode: _loanMode,
      ),
    );
    _setResult(
      [
        'Base payment: ${_money(result.basePayment)}',
        if (result.revisedPayment != result.basePayment)
          'Revised payment: ${_money(result.revisedPayment)}',
        'Total interest: ${_money(result.totalInterest)}',
        if (result.interestSaved > 0.005)
          'Interest saved: ${_money(result.interestSaved)}',
        if (result.tenureReducedPeriods > 0)
          'Tenure reduced by ${result.tenureReducedPeriods} periods',
        'Actual payments: ${result.actualPayments}',
      ],
      schedule: [
        'Prd Opening      Payment   Extra     Principal Interest  Closing',
        for (final r in result.schedule.take(36))
          '${r.period.toString().padLeft(2)} ${_money0(r.opening).padLeft(11)} ${_money0(r.payment).padLeft(9)} ${_money0(r.extraPayment).padLeft(9)} ${_money0(r.principal).padLeft(10)} ${_money0(r.interest).padLeft(8)} ${_money0(r.closing).padLeft(11)}',
        if (result.schedule.length > 36)
          '… (${result.schedule.length - 36} more periods)',
      ],
      chart: [
        for (
          var i = 0;
          i < result.schedule.length;
          i += (result.schedule.length / 12).ceil().clamp(1, 999)
        )
          result.schedule[i].closing,
      ],
      chartColor: Colors.indigo,
      kpis: [
        (
          label: 'Base Payment',
          value: _money(result.basePayment),
          pill: _short(result.basePayment),
        ),
        (
          label: 'Total Interest',
          value: _money(result.totalInterest),
          pill: _short(result.totalInterest),
        ),
        (
          label: 'Interest Saved',
          value: _money(result.interestSaved),
          pill: _short(result.interestSaved),
        ),
        (
          label: 'Term (periods)',
          value: '${result.actualPayments}',
          pill: null,
        ),
      ],
    );
  }

  void _calculateLoan() => _run(_computeLoan);
  // -------------------------------------------------------------------------
  // Tools: TVM, Compound Savings, NPV, FIRE, Bond, Global Tax
  // -------------------------------------------------------------------------

  Widget _buildTvm() {
    _ctrl('tvm.n', '360');
    _ctrl('tvm.iy', '6.5');
    _ctrl('tvm.pv', '250000');
    _ctrl('tvm.pmt', '');
    _ctrl('tvm.fv', '0');
    _ctrl('tvm.py', '12');
    _ctrl('tvm.cy', '12');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Leave exactly one variable blank to solve for it. '
          'Signs: money in +, money out −.',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        _field(
          'N (periods)',
          'tvm.n',
          unit: 'periods',
          step: 12,
          onChanged: () => _runLive(_calculateTvm),
        ),
        _field(
          'I/Y (% p.a.)',
          'tvm.iy',
          unit: '% p.a.',
          step: 0.25,
          onChanged: () => _runLive(_calculateTvm),
        ),
        _field(
          'PV (present value)',
          'tvm.pv',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_calculateTvm),
        ),
        _field(
          'PMT (periodic payment)',
          'tvm.pmt',
          unit: '${_preset.symbol}/per',
          step: 100,
          onChanged: () => _runLive(_calculateTvm),
        ),
        _field(
          'FV (future value)',
          'tvm.fv',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_calculateTvm),
        ),
        _field(
          'P/Y (payments / year)',
          'tvm.py',
          unit: '/yr',
          step: 1,
          onChanged: () => _runLive(_calculateTvm),
        ),
        _field(
          'C/Y (compounds / year)',
          'tvm.cy',
          unit: '/yr',
          step: 1,
          onChanged: () => _runLive(_calculateTvm),
        ),
        SwitchListTile(
          title: const Text('BEGIN mode (payments at period start)'),
          value: _tvmBegin,
          onChanged: (v) {
            setState(() => _tvmBegin = v);
            _runLive(_calculateTvm);
          },
        ),
        _calcButton('Solve TVM', () => _run(_calculateTvm)),
      ],
    );
  }

  void _calculateTvm() {
    final r = TvmEngine.solve(
      TvmInput(
        n: _numOrNull('tvm.n'),
        iy: _numOrNull('tvm.iy'),
        pv: _numOrNull('tvm.pv'),
        pmt: _numOrNull('tvm.pmt'),
        fv: _numOrNull('tvm.fv'),
        paymentsPerYear: _int('tvm.py'),
        compoundsPerYear: _int('tvm.cy'),
        begin: _tvmBegin,
      ),
    );
    String f2(double v) => v.toStringAsFixed(4);
    _setResult(
      [
        'Solved ${r.solvedVariable}:',
        'N    = ${f2(r.n)}',
        'I/Y  = ${f2(r.iy)}%',
        'PV   = ${_money(r.pv)}',
        'PMT  = ${_money(r.pmt)}',
        'FV   = ${_money(r.fv)}',
      ],
      kpis: [
        (label: 'Solved', value: r.solvedVariable, pill: null),
        (label: 'PV', value: _money(r.pv), pill: _short(r.pv)),
        (label: 'PMT', value: _money(r.pmt), pill: _short(r.pmt)),
        (label: 'FV', value: _money(r.fv), pill: _short(r.fv)),
      ],
    );
  }

  Widget _buildCompound() {
    _ctrl('comp.lump', '10000');
    _ctrl('comp.monthly', '200');
    _ctrl('comp.rate', '7');
    _ctrl('comp.years', '10');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          'Lump sum',
          'comp.lump',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_computeCompound),
        ),
        _field(
          'Recurring deposit / month',
          'comp.monthly',
          unit: '${_preset.symbol}/mo',
          step: 100,
          onChanged: () => _runLive(_computeCompound),
        ),
        _field(
          'Nominal rate (% p.a.)',
          'comp.rate',
          unit: '% p.a.',
          step: 0.5,
          onChanged: () => _runLive(_computeCompound),
        ),
        _field(
          'Years',
          'comp.years',
          unit: 'yrs',
          step: 1,
          onChanged: () => _runLive(_computeCompound),
        ),
        DropdownButton<CompoundingFrequency>(
          value: _compFrequency,
          isExpanded: true,
          items: [
            for (final f in CompoundingFrequency.values)
              DropdownMenuItem(value: f, child: Text(f.label)),
          ],
          onChanged: (v) {
            setState(() => _compFrequency = v!);
            _runLive(_computeCompound);
          },
        ),
        const SizedBox(height: 10),
        _timingSwitch<SavingsTiming>(
          _savingsTiming,
          SavingsTiming.beginningOfMonth,
          SavingsTiming.endOfMonth,
          (v) {
            setState(() => _savingsTiming = v);
            _runLive(_computeCompound);
          },
        ),
        _calcButton('Calculate Compound Savings', () => _run(_computeCompound)),
      ],
    );
  }

  void _computeCompound() {
    final r = CompoundSavingsEngine.calculate(
      CompoundSavingsInput(
        lumpSum: _num('comp.lump'),
        monthlyDeposit: _num('comp.monthly'),
        annualRatePct: _num('comp.rate'),
        years: _int('comp.years'),
        frequency: _compFrequency,
        timing: _savingsTiming,
      ),
    );
    final mr = CompoundSavingsEngine.monthlyRate(
      _num('comp.rate'),
      _compFrequency,
    );
    var balance = _num('comp.lump');
    final monthly = _num('comp.monthly');
    final beginning = _savingsTiming == SavingsTiming.beginningOfMonth;
    final chartValues = <double>[];
    final chartInvested = <double>[];
    for (var y = 0; y < _int('comp.years'); y++) {
      for (var m = 0; m < 12; m++) {
        if (beginning) balance += monthly;
        balance *= (1 + mr);
        if (!beginning) balance += monthly;
      }
      chartValues.add(balance);
      chartInvested.add(_num('comp.lump') + monthly * 12 * (y + 1));
    }
    _setResult(
      [
        'Future value: ${_money(r.futureValue)} (${_short(r.futureValue)})',
        'Total contributed: ${_money(r.totalContributed)}',
        'Interest earned: ${_money(r.interestEarned)}',
        'APY / EAR: ${r.apyPct.toStringAsFixed(4)}%',
      ],
      chart: chartValues,
      chartInvested: chartInvested,
      kpis: [
        (
          label: 'Future Value',
          value: _money(r.futureValue),
          pill: _short(r.futureValue),
        ),
        (
          label: 'Total Contributed',
          value: _money(r.totalContributed),
          pill: _short(r.totalContributed),
        ),
        (
          label: 'Interest Earned',
          value: _money(r.interestEarned),
          pill: _short(r.interestEarned),
        ),
        (
          label: 'APY / EAR',
          value: '${r.apyPct.toStringAsFixed(4)}%',
          pill: null,
        ),
      ],
    );
  }

  Widget _buildNpv() {
    _ctrl('npv.outlay', '100000');
    _ctrl('npv.rate', '10');
    _ctrl('npv.flows', '30000, 40000, 50000, 20000');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          'Initial outlay (t=0)',
          'npv.outlay',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_computeNpv),
        ),
        _field(
          'Discount rate (% p.a.)',
          'npv.rate',
          unit: '% p.a.',
          step: 0.5,
          onChanged: () => _runLive(_computeNpv),
        ),
        _field(
          'Annual cash flows (comma separated)',
          'npv.flows',
          onChanged: () => _runLive(_computeNpv),
        ),
        _calcButton('Analyze NPV', () => _run(_computeNpv)),
      ],
    );
  }

  void _computeNpv() {
    final flows = (_ctrls['npv.flows']?.text ?? '')
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .map((s) => double.tryParse(s.replaceAll(',', '')))
        .toList();
    if (flows.any((f) => f == null)) {
      throw const FormatException('Invalid cash flow list');
    }
    final r = NpvEngine.analyze(
      initialOutlay: _num('npv.outlay'),
      annualCashFlows: flows.cast<double>(),
      discountRatePct: _num('npv.rate'),
    );
    _setResult(
      [
        'NPV: ${_money(r.npv)}',
        'Profitability index: ${r.profitabilityIndex.toStringAsFixed(4)}',
        'PV of inflows: ${_money(r.presentValueOfInflows)}',
        'Payback: ${r.paybackYears == null ? 'never' : '${r.paybackYears!.toStringAsFixed(2)} years'}',
        'Discounted payback: ${r.discountedPaybackYears == null ? 'never' : '${r.discountedPaybackYears!.toStringAsFixed(2)} years'}',
      ],
      kpis: [
        (label: 'NPV', value: _money(r.npv), pill: _short(r.npv)),
        (
          label: 'Profitability Index',
          value: r.profitabilityIndex.toStringAsFixed(4),
          pill: null,
        ),
        (
          label: 'Payback',
          value: r.paybackYears == null
              ? 'never'
              : '${r.paybackYears!.toStringAsFixed(2)} yrs',
          pill: null,
        ),
        (
          label: 'Discounted Payback',
          value: r.discountedPaybackYears == null
              ? 'never'
              : '${r.discountedPaybackYears!.toStringAsFixed(2)} yrs',
          pill: null,
        ),
      ],
    );
  }

  Widget _buildFire() {
    _ctrl('fire.spending', '60000');
    _ctrl('fire.swr', '4');
    _ctrl('fire.current', '200000');
    _ctrl('fire.contrib', '12000');
    _ctrl('fire.return', '7');
    _ctrl('fire.inflation', '0');
    _ctrl('fire.years', '25');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          'Desired annual spending in retirement',
          'fire.spending',
          unit: '${_preset.symbol}/yr',
          step: 1000,
          onChanged: () => _runLive(_computeFire),
        ),
        _field(
          'Safe withdrawal rate SWR (%)',
          'fire.swr',
          unit: '%',
          step: 0.25,
          onChanged: () => _runLive(_computeFire),
        ),
        _field(
          'Current savings',
          'fire.current',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_computeFire),
        ),
        _field(
          'Annual contribution',
          'fire.contrib',
          unit: '${_preset.symbol}/yr',
          step: 500,
          onChanged: () => _runLive(_computeFire),
        ),
        _field(
          'Expected return (% p.a.)',
          'fire.return',
          unit: '% p.a.',
          step: 0.5,
          onChanged: () => _runLive(_computeFire),
        ),
        _field(
          'Inflation (% p.a.)',
          'fire.inflation',
          unit: '% p.a.',
          step: 0.5,
          onChanged: () => _runLive(_computeFire),
        ),
        _field(
          'Years to retirement',
          'fire.years',
          unit: 'yrs',
          step: 1,
          onChanged: () => _runLive(_computeFire),
        ),
        _calcButton('Plan Retirement / FIRE', () => _run(_computeFire)),
      ],
    );
  }

  void _computeFire() {
    final r = RetirementEngine.calculate(
      RetirementInput(
        desiredAnnualSpending: _num('fire.spending'),
        yearsToRetirement: _int('fire.years'),
        currentSavings: _num('fire.current'),
        annualContribution: _num('fire.contrib'),
        swrPct: _num('fire.swr'),
        expectedReturnPct: _num('fire.return'),
        inflationPct: _num('fire.inflation'),
      ),
    );
    _setResult(
      [
        'Required nest egg: ${_money(r.requiredNestEgg)} (${_short(r.requiredNestEgg)})',
        'Required today: ${_money(r.requiredToday)}',
        'Projected savings: ${_money(r.projectedSavings)}',
        r.onTrack
            ? 'Surplus: ${_money(r.surplus)} ✓ on track'
            : 'Gap to close: ${_money(r.gap)}',
      ],
      kpis: [
        (
          label: 'Required Nest Egg',
          value: _money(r.requiredNestEgg),
          pill: _short(r.requiredNestEgg),
        ),
        (
          label: 'Required Today',
          value: _money(r.requiredToday),
          pill: _short(r.requiredToday),
        ),
        (
          label: 'Projected Savings',
          value: _money(r.projectedSavings),
          pill: _short(r.projectedSavings),
        ),
        (
          label: r.onTrack ? 'Surplus' : 'Gap',
          value: _money(r.onTrack ? r.surplus : r.gap),
          pill: _short(r.onTrack ? r.surplus : r.gap),
        ),
      ],
    );
  }

  Widget _buildBond() {
    _ctrl('bond.face', '1000');
    _ctrl('bond.coupon', '5');
    _ctrl('bond.years', '10');
    _ctrl('bond.ytm', '4');
    _ctrl('bond.price', '1081.76');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Price at YTM')),
            ButtonSegment(value: true, label: Text('Yield from price')),
          ],
          selected: {_bondYieldMode},
          onSelectionChanged: (s) {
            setState(() => _bondYieldMode = s.first);
            _runLive(_computeBond);
          },
        ),
        const SizedBox(height: 8),
        _field(
          'Face value',
          'bond.face',
          unit: _preset.symbol,
          step: 100,
          onChanged: () => _runLive(_computeBond),
        ),
        _field(
          'Coupon rate (% p.a.)',
          'bond.coupon',
          unit: '% p.a.',
          step: 0.25,
          onChanged: () => _runLive(_computeBond),
        ),
        _field(
          'Years to maturity',
          'bond.years',
          unit: 'yrs',
          step: 1,
          onChanged: () => _runLive(_computeBond),
        ),
        DropdownButton<int>(
          value: _bondFreq,
          isExpanded: true,
          items: const [
            DropdownMenuItem(value: 1, child: Text('Annual coupons')),
            DropdownMenuItem(value: 2, child: Text('Semi-annual coupons')),
            DropdownMenuItem(value: 4, child: Text('Quarterly coupons')),
            DropdownMenuItem(value: 12, child: Text('Monthly coupons')),
          ],
          onChanged: (v) {
            setState(() => _bondFreq = v!);
            _runLive(_computeBond);
          },
        ),
        if (!_bondYieldMode)
          _field(
            'Yield to maturity (% p.a.)',
            'bond.ytm',
            unit: '% p.a.',
            step: 0.25,
            onChanged: () => _runLive(_computeBond),
          ),
        if (_bondYieldMode)
          _field(
            'Market price',
            'bond.price',
            unit: _preset.symbol,
            step: 10,
            onChanged: () => _runLive(_computeBond),
          ),
        _calcButton('Calculate Bond', () => _run(_computeBond)),
      ],
    );
  }

  void _computeBond() {
    if (_bondYieldMode) {
      final ytm = BondEngine.yieldFromPrice(
        price: _num('bond.price'),
        faceValue: _num('bond.face'),
        couponRatePct: _num('bond.coupon'),
        yearsToMaturity: _num('bond.years'),
        couponsPerYear: _bondFreq,
      );
      final cy = BondEngine.currentYield(
        price: _num('bond.price'),
        faceValue: _num('bond.face'),
        couponRatePct: _num('bond.coupon'),
      );
      _setResult(
        [
          'Yield to maturity: ${ytm.toStringAsFixed(4)}%',
          'Current yield: ${cy.toStringAsFixed(4)}%',
        ],
        kpis: [
          (label: 'YTM', value: '${ytm.toStringAsFixed(4)}%', pill: null),
          (
            label: 'Current Yield',
            value: '${cy.toStringAsFixed(4)}%',
            pill: null,
          ),
        ],
      );
    } else {
      final r = BondEngine.price(
        faceValue: _num('bond.face'),
        couponRatePct: _num('bond.coupon'),
        yearsToMaturity: _num('bond.years'),
        ytmPct: _num('bond.ytm'),
        couponsPerYear: _bondFreq,
      );
      _setResult(
        [
          'Clean price: ${_money(r.cleanPrice)}',
          'Coupon per period: ${_money(r.couponPerPeriod)}',
          'Current yield: ${r.currentYieldPct.toStringAsFixed(4)}%',
          'Accrued interest: ${_money(r.accruedInterest)} (settlement on coupon date)',
        ],
        kpis: [
          (
            label: 'Clean Price',
            value: _money(r.cleanPrice),
            pill: _short(r.cleanPrice),
          ),
          (
            label: 'Coupon / Period',
            value: _money(r.couponPerPeriod),
            pill: null,
          ),
          (
            label: 'Current Yield',
            value: '${r.currentYieldPct.toStringAsFixed(4)}%',
            pill: null,
          ),
          (
            label: 'Accrued Interest',
            value: _money(r.accruedInterest),
            pill: null,
          ),
        ],
      );
    }
  }

  Widget _buildGlobalTax() {
    _ctrl('tax.income', '85000');
    _ctrl('tax.brackets', '10000:10, 40000:20, 100000:30, inf:40');
    _ctrl('cg.sale', '50000');
    _ctrl('cg.cost', '30000');
    _ctrl('cg.holdingYears', '0.5');
    _ctrl('cg.shortRate', '20');
    _ctrl('cg.longRate', '15');
    _ctrl('cg.threshold', '1');
    _ctrl('cg.exemption', '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Marginal income tax (your brackets)',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        _field(
          'Taxable income',
          'tax.income',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_computeTaxIncome),
        ),
        _field(
          'Brackets upTo:ratePct (last: inf)',
          'tax.brackets',
          onChanged: () => _runLive(_computeTaxIncome),
        ),
        _calcButton('Calculate Income Tax', () => _run(_computeTaxIncome)),
        const Divider(),
        const Text(
          'Capital gains',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        _field(
          'Sale value',
          'cg.sale',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_computeCapitalGains),
        ),
        _field(
          'Cost basis',
          'cg.cost',
          unit: _preset.symbol,
          step: 1000,
          onChanged: () => _runLive(_computeCapitalGains),
        ),
        _field(
          'Holding period (years)',
          'cg.holdingYears',
          unit: 'yrs',
          step: 0.25,
          onChanged: () => _runLive(_computeCapitalGains),
        ),
        _field(
          'Short-term rate (%)',
          'cg.shortRate',
          unit: '%',
          step: 0.5,
          onChanged: () => _runLive(_computeCapitalGains),
        ),
        _field(
          'Long-term rate (%)',
          'cg.longRate',
          unit: '%',
          step: 0.5,
          onChanged: () => _runLive(_computeCapitalGains),
        ),
        _field(
          'Short/long threshold (years)',
          'cg.threshold',
          unit: 'yrs',
          step: 0.5,
          onChanged: () => _runLive(_computeCapitalGains),
        ),
        _field(
          'Long-term exemption',
          'cg.exemption',
          unit: _preset.symbol,
          step: 100,
          onChanged: () => _runLive(_computeCapitalGains),
        ),
        _calcButton(
          'Calculate Capital Gains',
          () => _run(_computeCapitalGains),
        ),
      ],
    );
  }

  void _computeTaxIncome() {
    final brackets = _parseBrackets(_ctrls['tax.brackets']!.text);
    final income = _num('tax.income');
    final r = GlobalTaxEngine.marginalIncomeTax(
      taxableIncome: income,
      brackets: brackets,
    );
    _setResult(
      [
        'Tax: ${_money(r.baseTax)}',
        'Marginal rate: ${r.marginalRatePct.toStringAsFixed(2)}%',
        'Effective rate: ${r.effectiveRatePct.toStringAsFixed(4)}%',
      ],
      schedule: [
        for (final b in r.breakdown)
          'up to ${_money0(b.upTo.isInfinite ? income : b.upTo)} @ ${b.ratePct}%: ${_money(b.tax)}',
      ],
      kpis: [
        (label: 'Tax', value: _money(r.baseTax), pill: _short(r.baseTax)),
        (
          label: 'Marginal Rate',
          value: '${r.marginalRatePct.toStringAsFixed(2)}%',
          pill: null,
        ),
        (
          label: 'Effective Rate',
          value: '${r.effectiveRatePct.toStringAsFixed(4)}%',
          pill: null,
        ),
        (label: 'Taxable Income', value: _money(income), pill: _short(income)),
      ],
    );
  }

  void _computeCapitalGains() {
    final r = GlobalTaxEngine.capitalGains(
      saleValue: _num('cg.sale'),
      cost: _num('cg.cost'),
      holdingYears: _num('cg.holdingYears'),
      shortTermRatePct: _num('cg.shortRate'),
      longTermRatePct: _num('cg.longRate'),
      shortTermThresholdYears: _num('cg.threshold'),
      longTermExemption: _num('cg.exemption'),
    );
    _setResult(
      [
        'Gain: ${_money(r.gain)} (${r.kind})',
        'Taxable gain: ${_money(r.taxableGain)}',
        'Tax: ${_money(r.tax)}',
      ],
      kpis: [
        (label: 'Gain', value: _money(r.gain), pill: _short(r.gain)),
        (
          label: 'Taxable Gain',
          value: _money(r.taxableGain),
          pill: _short(r.taxableGain),
        ),
        (label: 'Tax', value: _money(r.tax), pill: _short(r.tax)),
        (label: 'Kind', value: r.kind, pill: null),
      ],
    );
  }

  List<MarginalBracket> _parseBrackets(String text) {
    final brackets = <MarginalBracket>[];
    for (final part in text.split(',')) {
      final kv = part.trim().split(':');
      if (kv.length != 2) {
        throw FormatException('Invalid bracket: "$part" (use upTo:rate)');
      }
      final upText = kv[0].trim().toLowerCase();
      final upTo = (upText == 'inf' || upText == 'infinity')
          ? double.infinity
          : double.tryParse(upText.replaceAll(',', ''));
      final rate = double.tryParse(kv[1].trim());
      if (upTo == null || rate == null) {
        throw FormatException('Invalid bracket: "$part"');
      }
      brackets.add(MarginalBracket(upTo, rate));
    }
    return brackets;
  }
}

/// Immutable finance result snapshot lifted to the shell so the wide
/// right pane can render the Results & Analytics dashboard.
class FinanceSnapshot {
  const FinanceSnapshot({
    this.kpis = const [],
    this.resultLines = const [],
    this.scheduleLines = const [],
    this.chartValues = const [],
    this.chartInvested,
    this.chartColor = const Color(0xFF00897B),
    this.decimals = 2,
    this.groupingMode = GroupingMode.international,
    this.currencyCode = 'USD',
  });

  final List<({String label, String value, String? pill})> kpis;
  final List<String> resultLines;
  final List<String> scheduleLines;
  final List<double> chartValues;
  final List<double>? chartInvested;
  final Color chartColor;
  final int decimals;
  final GroupingMode groupingMode;
  final String currencyCode;
}

/// 2x2 / 4-card KPI grid with tabular numerals and shorthand pills.
class FinanceKpiGrid extends StatelessWidget {
  const FinanceKpiGrid({super.key, required this.kpis});

  final List<({String label, String value, String? pill})> kpis;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 2.1,
      ),
      itemCount: kpis.length,
      itemBuilder: (context, i) {
        final k = kpis[i];
        return Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  k.label.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          k.value,
                          maxLines: 1,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    if (k.pill != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(k.pill!, style: theme.textTheme.labelSmall),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Full-width schedule with styled header, alternating rows, tabular
/// numerals, horizontal scroll, and a Copy CSV action.
class FinanceScheduleTable extends StatelessWidget {
  const FinanceScheduleTable({super.key, required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (lines.isEmpty) return const SizedBox.shrink();
    final csv = lines
        .map((l) => l.trim().split(RegExp(r'\s{2,}')).join(','))
        .join('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Schedule', style: theme.textTheme.titleSmall),
            ),
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy CSV'),
              onPressed: () => Clipboard.setData(ClipboardData(text: csv)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Card(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: IntrinsicWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < lines.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      color: i == 0
                          ? theme.colorScheme.surfaceContainerHighest
                          : (i.isOdd
                                ? theme.colorScheme.surfaceContainerLowest
                                : null),
                      child: Text(
                        lines[i],
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          fontWeight: i == 0
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Stacked bar chart: invested amount at the base, growth on top, with
/// Y-axis ticks, X-axis year markers, legend, and tap/hover readout.
class FinanceChart extends StatefulWidget {
  const FinanceChart({
    super.key,
    required this.values,
    this.invested,
    required this.color,
    required this.decimals,
    required this.groupingMode,
    this.currencyCode = 'USD',
    this.height = 170,
  });

  final List<double> values;
  final List<double>? invested;
  final Color color;
  final int decimals;
  final GroupingMode groupingMode;
  final String currencyCode;
  final double height;

  @override
  State<FinanceChart> createState() => _FinanceChartState();
}

class _FinanceChartState extends State<FinanceChart> {
  int? _hover;

  Widget _legendDot(Color c) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );

  @override
  Widget build(BuildContext context) {
    final values = widget.values;
    if (values.isEmpty) return const SizedBox.shrink();
    var maxV = 0.0;
    for (final v in values) {
      if (v > maxV) maxV = v;
    }
    final ticks = [
      for (var i = 0; i <= 3; i++)
        groupIntegerDigits(
          (maxV * i / 3).round().toString(),
          widget.groupingMode,
        ),
    ];
    final basePreset = currencyByCode(widget.currencyCode);
    final readoutPreset = CurrencyPreset(
      basePreset.code,
      basePreset.symbol,
      basePreset.name,
      widget.decimals,
    );
    final theme = Theme.of(context);
    final hover = _hover;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _legendDot(widget.color),
            const SizedBox(width: 5),
            Text(
              widget.invested != null ? 'Growth' : 'Balance',
              style: theme.textTheme.labelMedium,
            ),
            if (widget.invested != null) ...[
              const SizedBox(width: 12),
              _legendDot(const Color(0xFF90A4AE)),
              const SizedBox(width: 5),
              Text('Invested', style: theme.textTheme.labelMedium),
            ],
            const Spacer(),
            if (hover != null && hover < values.length)
              Text(
                'Year ${hover + 1}: ${formatCurrency(values[hover], readoutPreset, grouping: widget.groupingMode)}',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            void pick(Offset pos) {
              const left = 54.0;
              const right = 8.0;
              final plotW = constraints.maxWidth - left - right;
              if (plotW <= 0) return;
              final idx = ((pos.dx - left) / (plotW / values.length)).floor();
              final clamped = idx.clamp(0, values.length - 1);
              if (clamped != _hover) setState(() => _hover = clamped);
            }

            return GestureDetector(
              onTapDown: (d) => pick(d.localPosition),
              onPanUpdate: (d) => pick(d.localPosition),
              child: SizedBox(
                height: widget.height,
                child: CustomPaint(
                  painter: _StackedBarsPainter(
                    values: values,
                    invested: widget.invested,
                    color: widget.color,
                    hoverIndex: _hover,
                    tickLabels: ticks,
                  ),
                  size: Size.infinite,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _StackedBarsPainter extends CustomPainter {
  _StackedBarsPainter({
    required this.values,
    required this.invested,
    required this.color,
    required this.hoverIndex,
    required this.tickLabels,
  });

  final List<double> values;
  final List<double>? invested;
  final Color color;
  final int? hoverIndex;
  final List<String> tickLabels;

  static const double _left = 54;
  static const double _right = 8;
  static const double _top = 6;
  static const double _bottom = 18;

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    if (n == 0) return;
    final plotW = size.width - _left - _right;
    final plotH = size.height - _top - _bottom;
    if (plotW <= 0 || plotH <= 0) return;
    var maxV = 0.0;
    for (final v in values) {
      if (v > maxV) maxV = v;
    }
    if (maxV <= 0) maxV = 1;
    final textStyle = TextStyle(color: Colors.grey.shade600, fontSize: 10);
    for (var t = 0; t < 4; t++) {
      final y = _top + plotH - plotH * t / 3;
      canvas.drawLine(
        Offset(_left, y),
        Offset(size.width - _right, y),
        Paint()
          ..color = Colors.grey.withValues(alpha: t == 0 ? 0.5 : 0.2)
          ..strokeWidth = 1,
      );
      final tp = TextPainter(
        text: TextSpan(text: tickLabels[t], style: textStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: _left - 6);
      tp.paint(canvas, Offset(_left - 6 - tp.width, y - tp.height / 2));
    }
    final slot = plotW / n;
    final barW = (slot * 0.62).clamp(2.0, 40.0);
    final step = (n / 6).ceil().clamp(1, n);
    final baseY = _top + plotH;
    for (var i = 0; i < n; i++) {
      final total = values[i] < 0 ? 0.0 : values[i];
      final invRaw = invested != null && i < invested!.length
          ? invested![i]
          : 0.0;
      final inv = invRaw.clamp(0.0, total);
      final isHover = hoverIndex == i;
      final x = _left + slot * i + (slot - barW) / 2;
      final invH = plotH * inv / maxV;
      final totH = plotH * total / maxV;
      if (invested != null) {
        if (invH > 0) {
          canvas.drawRect(
            Rect.fromLTWH(x, baseY - invH, barW, invH),
            Paint()
              ..color = const Color(0xFF90A4AE)
                  .withValues(alpha: isHover ? 1 : 0.85),
          );
        }
        final gH = totH - invH;
        if (gH > 0) {
          canvas.drawRect(
            Rect.fromLTWH(x, baseY - totH, barW, gH),
            Paint()..color = color.withValues(alpha: isHover ? 1 : 0.8),
          );
        }
      } else if (totH > 0) {
        canvas.drawRect(
          Rect.fromLTWH(x, baseY - totH, barW, totH),
          Paint()..color = color.withValues(alpha: isHover ? 1 : 0.8),
        );
      }
      if (isHover) {
        canvas.drawRect(
          Rect.fromLTWH(x - 1, baseY - totH - 1, barW + 2, totH + 2),
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
      if (i % step == 0 || i == n - 1) {
        final tp = TextPainter(
          text: TextSpan(text: 'Y${i + 1}', style: textStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout(maxWidth: slot + 8);
        tp.paint(canvas, Offset(x + barW / 2 - tp.width / 2, baseY + 3));
      }
    }
    canvas.drawLine(
      Offset(_left, baseY),
      Offset(size.width - _right, baseY),
      Paint()..color = Colors.grey.shade500,
    );
  }

  @override
  bool shouldRepaint(covariant _StackedBarsPainter old) =>
      values != old.values ||
      invested != old.invested ||
      hoverIndex != old.hoverIndex ||
      tickLabels != old.tickLabels;
}

/// Wide right-pane Results & Analytics dashboard (height-240 chart).
class FinanceDashboard extends StatelessWidget {
  const FinanceDashboard({
    super.key,
    required this.snapshot,
    this.chartHeight = 240,
  });

  final FinanceSnapshot snapshot;
  final double chartHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Results & Analytics', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (snapshot.kpis.isNotEmpty) FinanceKpiGrid(kpis: snapshot.kpis),
          if (snapshot.resultLines.isNotEmpty) ...[
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in snapshot.resultLines)
                      Text(
                        line,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (snapshot.chartValues.isNotEmpty) ...[
            const SizedBox(height: 12),
            FinanceChart(
              values: snapshot.chartValues,
              invested: snapshot.chartInvested,
              color: snapshot.chartColor,
              decimals: snapshot.decimals,
              groupingMode: snapshot.groupingMode,
              currencyCode: snapshot.currencyCode,
              height: chartHeight,
            ),
          ],
          if (snapshot.scheduleLines.isNotEmpty) ...[
            const SizedBox(height: 12),
            FinanceScheduleTable(lines: snapshot.scheduleLines),
          ],
        ],
      ),
    );
  }
}
