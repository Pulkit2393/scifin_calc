import 'package:flutter/material.dart';

import 'theme.dart';

/// Hardware-ergonomic calculator key (CALC_PRO_SPEC.md §2).
/// Shows the SHIFT legend in gold while SHIFT is active.
class CalcKeyButton extends StatelessWidget {
  const CalcKeyButton({
    super.key,
    required this.label,
    this.shiftLabel,
    required this.shifted,
    required this.onPressed,
    this.kind = CalcKeyKind.normal,
    this.enabled = true,
    this.locked = false,
  });

  final String label;
  final String? shiftLabel;
  final bool shifted;
  final bool locked;
  final VoidCallback? onPressed;
  final CalcKeyKind kind;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final showShift = shifted && shiftLabel != null;
    final text = showShift ? shiftLabel! : label;

    Color bg;
    Color fg;
    switch (kind) {
      case CalcKeyKind.shift:
        final active = shifted;
        bg = active
            ? kShiftGold
            : (isDark ? const Color(0xFF2A2C33) : Colors.white);
        fg = active ? Colors.black : kShiftGold;
        break;
      case CalcKeyKind.mode:
        bg = kModeBlue;
        fg = Colors.white;
        break;
      case CalcKeyKind.danger:
        bg = kDangerRed;
        fg = Colors.white;
        break;
      case CalcKeyKind.equals:
        bg = theme.colorScheme.primary;
        fg = isDark ? Colors.black : Colors.white;
        break;
      case CalcKeyKind.memory:
        bg = isDark ? const Color(0xFF23252B) : const Color(0xFFEDEFF3);
        fg = theme.colorScheme.onSurface;
        break;
      case CalcKeyKind.normal:
        bg = isDark ? const Color(0xFF23252B) : Colors.white;
        fg = theme.colorScheme.onSurface;
        break;
    }
    if (showShift && kind != CalcKeyKind.shift && kind != CalcKeyKind.equals) {
      fg = kShiftGold;
    }

    return Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: enabled ? bg : bg.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: enabled ? onPressed : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (shiftLabel != null && kind != CalcKeyKind.shift)
                    Text(
                      shiftLabel!,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: (enabled ? fg : fg.withValues(alpha: 0.4))
                            .withValues(alpha: showShift ? 1.0 : 0.55),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: kind == CalcKeyKind.equals ? 22 : 15,
                      fontWeight: FontWeight.w700,
                      color: enabled ? fg : fg.withValues(alpha: 0.4),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (kind == CalcKeyKind.shift && locked)
                    const Text(
                      'LOCK',
                      style: TextStyle(fontSize: 8, color: kShiftGold),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum CalcKeyKind { normal, shift, mode, danger, equals, memory }

/// One keypad row: equal-width keys at a fixed readable height.
Widget keyRow(List<Widget> keys, {double height = 56}) {
  return SizedBox(
    height: height,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final k in keys) Expanded(child: k)],
    ),
  );
}

/// 4-way D-Pad with central OK pill (spec §2.1).
class DPad extends StatelessWidget {
  const DPad({super.key, required this.onDirection, required this.onOk});

  final void Function(String direction) onDirection;
  final VoidCallback onOk;

  @override
  Widget build(BuildContext context) {
    Widget cell(String label, String dir) => CalcKeyButton(
      label: label,
      shifted: false,
      kind: CalcKeyKind.memory,
      onPressed: () => onDirection(dir),
    );
    return SizedBox(
      width: 168,
      height: 168,
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                const Expanded(child: SizedBox()),
                Expanded(child: cell('▲', 'up')),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(child: cell('◀', 'left')),
                Expanded(
                  child: CalcKeyButton(
                    label: 'OK',
                    shifted: false,
                    kind: CalcKeyKind.equals,
                    onPressed: onOk,
                  ),
                ),
                Expanded(child: cell('▶', 'right')),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                const Expanded(child: SizedBox()),
                Expanded(child: cell('▼', 'down')),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
