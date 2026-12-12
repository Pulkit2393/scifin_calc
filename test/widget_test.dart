import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scifin_calc/main.dart';

void main() {
  testWidgets('app boots to Scientific mode with keypad', (tester) async {
    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    expect(find.text('SCIENTIFIC'), findsOneWidget);
    expect(find.text('DEG'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
      findsOneWidget,
    );
    expect(find.byTooltip('Back to Scientific'), findsNothing);
    expect(find.text('SHIFT'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);

    // Type 2 + 3 × 4 = 14 through the on-screen keys.
    await tester.tap(find.text('2'));
    await tester.pump();
    await tester.tap(find.text('+'));
    await tester.pump();
    await tester.tap(find.text('3'));
    await tester.pump();
    await tester.tap(find.text('×'));
    await tester.pump();
    await tester.tap(find.text('4'));
    await tester.pump();
    await tester.tap(find.text('='));
    await tester.pump();

    expect(find.textContaining('14'), findsWidgets);
  });

  testWidgets('MODE dialog lists all 8 modes', (tester) async {
    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Select mode'), findsOneWidget);
    for (final label in [
      'Scientific',
      'Basic',
      'Complex',
      'Base In',
      'Matrix',
      'Equation',
      'Graph',
      'Finance',
    ]) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.tap(find.text('Finance'));
    await tester.pumpAndSettle();
    expect(find.text('FINANCE'), findsOneWidget);
    expect(find.text('DCA / SIP'), findsOneWidget);
  });

  testWidgets('drawer exposes Settings History Scenarios Help About', (
    tester,
  ) async {
    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    for (final label in [
      'Settings',
      'History',
      'Saved Scenarios',
      'Help',
      'About',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
  });
  testWidgets('Rule of 9: 9x9 matrix via chips, Identity preset, det', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Matrix'));
    await tester.pumpAndSettle();

    // One-tap dimension chips: rows 9 and cols 9.
    final nineChips = find.widgetWithText(ChoiceChip, '9');
    expect(nineChips, findsWidgets);
    await tester.tap(nineChips.first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '9').last);
    await tester.pumpAndSettle();
    expect(
      find.text(
        '9\u00d7'
        '9',
      ),
      findsWidgets,
    );

    // Sparse-friendly presets: Identity needs no cell typing.
    await tester.tap(find.widgetWithText(ActionChip, 'Identity (I)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'det').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('det(MatA) = 1'), findsWidgets);
  });

  testWidgets('Rule of 9: linear x9 header and degree-9 sparse solve', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Equation'));
    await tester.pumpAndSettle();

    // Linear system: selecting 9 unknowns shows the x9 header.
    await tester.tap(find.widgetWithText(ChoiceChip, '9').first);
    await tester.pumpAndSettle();
    expect(find.text('x9'), findsWidgets);

    // Polynomial: degree 9, sparse input a9=1 (default), a0=-1.
    await tester.tap(find.text('Polynomial').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '9').first);
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    expect(fields, findsWidgets);
    await tester.enterText(fields.last, '-1');
    await tester.pump();

    await tester.tap(find.textContaining('Solve').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('x9 = 1'), findsWidgets);
  });
  testWidgets('Finance round-trip via top bar, pill and Escape', (
    tester,
  ) async {
    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    final topBarMode = find.descendant(
      of: find.byType(AppBar),
      matching: find.text('MODE'),
    );
    expect(topBarMode, findsOneWidget);
    expect(find.byTooltip('Back to Scientific'), findsNothing);

    // Scientific -> Finance via the persistent top-bar MODE button.
    await tester.tap(topBarMode);
    await tester.pumpAndSettle();
    expect(find.text('Select mode'), findsOneWidget);
    await tester.tap(find.text('Finance'));
    await tester.pumpAndSettle();
    expect(find.text('FINANCE'), findsOneWidget);
    expect(find.byTooltip('Back to Scientific'), findsOneWidget);

    // Escape (no modal/drawer open) returns straight to Scientific.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('SCIENTIFIC'), findsOneWidget);
    expect(find.byTooltip('Back to Scientific'), findsNothing);

    // Re-enter Finance via the tappable top-right pill, leave via <- Calc.
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    expect(find.text('Select mode'), findsOneWidget);
    await tester.tap(find.text('Finance').last);
    await tester.pumpAndSettle();
    expect(find.text('FINANCE'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to Scientific'));
    await tester.pumpAndSettle();
    expect(find.text('SCIENTIFIC'), findsOneWidget);
  });

  testWidgets('Graph returns to Scientific via top-bar pill and back icon', (
    tester,
  ) async {
    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Graph'));
    await tester.pumpAndSettle();
    expect(find.text('GRAPH'), findsOneWidget);
    expect(find.byTooltip('Back to Scientific'), findsOneWidget);

    // The pill reopens the selector from Graph; pick Scientific there.
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    expect(find.text('Select mode'), findsOneWidget);
    await tester.tap(find.text('Scientific'));
    await tester.pumpAndSettle();
    expect(find.text('SCIENTIFIC'), findsOneWidget);
    expect(find.byTooltip('Back to Scientific'), findsNothing);

    // Drawer Switch Mode entry also opens the selector.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Switch Mode'), findsOneWidget);
    await tester.tap(find.text('Switch Mode'));
    await tester.pumpAndSettle();
    expect(find.text('Select mode'), findsOneWidget);
    await tester.tap(find.text('Basic'));
    await tester.pumpAndSettle();
    expect(find.text('BASIC'), findsOneWidget);
    expect(find.byTooltip('Back to Scientific'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to Scientific'));
    await tester.pumpAndSettle();
    expect(find.text('SCIENTIFIC'), findsOneWidget);
  });
  testWidgets('narrow 360x800 portrait: Finance round-trip, no overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    expect(find.text('SCIENTIFIC'), findsOneWidget);
    expect(find.byTooltip('Back to Scientific'), findsNothing);
    expect(tester.takeException(), isNull);

    // Pill opens the selector at 360px; pick Finance.
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    expect(find.text('Select mode'), findsOneWidget);
    await tester.tap(find.text('Finance'));
    await tester.pumpAndSettle();

    expect(find.text('FINANCE'), findsOneWidget);
    expect(find.byTooltip('Back to Scientific'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Compact leading back icon returns to Scientific.
    await tester.tap(find.byTooltip('Back to Scientific'));
    await tester.pumpAndSettle();
    expect(find.text('SCIENTIFIC'), findsOneWidget);
    expect(find.byTooltip('Back to Scientific'), findsNothing);
    expect(tester.takeException(), isNull);

    // Pill stays interactive in Scientific too; round-trip once more.
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Graph'));
    await tester.pumpAndSettle();
    expect(find.text('GRAPH'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Back to Scientific'));
    await tester.pumpAndSettle();
    expect(find.text('SCIENTIFIC'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('system back: Finance -> Scientific, drawer closes first', (
    tester,
  ) async {
    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finance'));
    await tester.pumpAndSettle();
    expect(find.text('FINANCE'), findsOneWidget);

    // System back returns to Scientific instead of popping the root.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('SCIENTIFIC'), findsOneWidget);
    expect(find.byType(SciFinApp), findsOneWidget);

    // Back again from Finance with the drawer open closes the drawer
    // first and leaves the mode untouched.
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finance').last);
    await tester.pumpAndSettle();
    expect(find.text('FINANCE'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Switch Mode'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Switch Mode'), findsNothing);
    expect(find.text('FINANCE'), findsOneWidget);

    // Next back lands on Scientific.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('SCIENTIFIC'), findsOneWidget);
  });
  testWidgets('global finance: currency pill switches, Tools TVM solves', (
    tester,
  ) async {
    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finance'));
    await tester.pumpAndSettle();
    expect(find.text('FINANCE'), findsOneWidget);
    expect(find.text('DCA / SIP'), findsOneWidget);
    expect(find.text('Drawdown'), findsOneWidget);
    expect(find.text('Loan / EMI'), findsOneWidget);

    // Currency pill: USD -> JPY.
    await tester.tap(find.textContaining(r'$ USD'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('¥ JPY').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('¥ JPY'), findsWidgets);

    // Tools dropdown -> TVM Solver with defaults (PMT blank) solves.
    await tester.tap(find.text('Tools ▾'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TVM Solver'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Solve TVM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solve TVM'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Solved PMT'), findsWidgets);
    expect(find.textContaining('¥'), findsWidgets);
  });

  testWidgets('finance field typing edits live and never leaks to the LCD', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SciFinApp());
    await tester.pump();

    // Seed the Scientific LCD with 77 so any leak is visible later.
    await tester.tap(find.text('7'));
    await tester.pump();
    await tester.tap(find.text('7'));
    await tester.pump();

    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finance'));
    await tester.pumpAndSettle();
    expect(find.text('FINANCE'), findsOneWidget);

    final field = find.widgetWithText(TextField, 'Periodic investment / month');
    expect(field, findsOneWidget);
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, '600');
    await tester.pumpAndSettle();

    final textField = tester.widget<TextField>(field);
    expect(textField.controller!.text, '600');
    // Live recalc: $600/mo at 12% for 10y (begin) matures to $139,403.xx.
    expect(find.textContaining('139,403'), findsWidgets);

    // Hardware digit key events while the field is focused must not
    // reach the calculator LCD (focus guard) and must not corrupt the
    // field. (In widget tests sendKeyEvent digits do not insert into
    // EditableText even in a plain TextField \u2014 insertion goes through
    // the platform text-input channel exercised by enterText above \u2014
    // so the leak assertion below is the observable contract.)
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await tester.pump();
    expect(textField.controller!.text, '600');

    // Back in Scientific the LCD still shows only the original 77.
    await tester.tap(find.byTooltip('Back to Scientific'));
    await tester.pumpAndSettle();
    expect(find.text('SCIENTIFIC'), findsOneWidget);
    expect(find.textContaining('6009'), findsNothing);
    expect(find.textContaining('77600'), findsNothing);
    expect(find.textContaining('77'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide 1280x800 finance dashboard renders with no duplicate LCD', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SciFinApp());
    await tester.pump();
    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finance'));
    await tester.pumpAndSettle();
    expect(find.text('FINANCE'), findsOneWidget);

    await tester.ensureVisible(find.text('Calculate DCA / SIP'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calculate DCA / SIP'));
    await tester.pumpAndSettle();

    // Right-pane Results & Analytics dashboard: KPIs, chart, schedule.
    expect(find.text('Results & Analytics'), findsOneWidget);
    expect(find.text('TOTAL INVESTED'), findsWidgets);
    expect(find.text('TOTAL GAIN'), findsWidgets);
    expect(find.text('NOMINAL MATURITY'), findsWidgets);
    expect(find.text('REAL VALUE'), findsWidgets);
    expect(find.textContaining('116,169'), findsWidgets);
    expect(find.text('Schedule'), findsWidgets);
    expect(find.text('Copy CSV'), findsOneWidget);
    expect(find.text('Invested'), findsWidgets);
    expect(find.text('Growth'), findsWidgets);
    // No calculator keypad/LCD chrome duplicated in Finance.
    expect(find.text('SHIFT'), findsNothing);
    expect(find.text('='), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('finance rate field: raw keys unhandled, 15.5 live KPIs, '
      'focus kept across rebuilds', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SciFinApp());
    await tester.pump();
    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('MODE')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finance'));
    await tester.pumpAndSettle();
    expect(find.text('FINANCE'), findsOneWidget);

    final field = find.widgetWithText(TextField, 'Expected return (% p.a.)');
    expect(field, findsOneWidget);
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();

    bool inEditable() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>() !=
        null;
    expect(inEditable(), isTrue);

    // Raw hardware keys 1, 5, ., 5 while the field is focused: with
    // keypad bindings detached in Finance they must NOT be consumed
    // by shortcuts (handled == false), so on macOS the engine delivers
    // them to the field as text instead of the LCD. (In widget tests,
    // character insertion travels the IME channel \u2014 enterText \u2014
    // exercised below; sendKeyEvent alone never inserts characters.)
    for (final key in [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.period,
      LogicalKeyboardKey.digit5,
    ]) {
      final handled = await tester.sendKeyEvent(key);
      await tester.pump();
      expect(
        handled,
        isFalse,
        reason: 'key $key consumed by shortcuts while editing',
      );
    }
    expect(inEditable(), isTrue);

    await tester.enterText(field, '15.5');
    await tester.pumpAndSettle();
    final textField = tester.widget<TextField>(field);
    expect(textField.controller!.text, '15.5');
    // Focus survives the live-recalculation setState rebuilds.
    expect(inEditable(), isTrue);
    await tester.pump();
    expect(inEditable(), isTrue);

    // Live KPIs at 15.5%: maturity $143,701.11, gain $83,701.11.
    expect(find.textContaining('143,701'), findsWidgets);
    expect(find.textContaining('83,701'), findsWidgets);
    expect(find.text('TOTAL GAIN'), findsWidgets);
    expect(find.text('NOMINAL MATURITY'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
