import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// CAPHA's look (owner 2026-12-18: «خذ التصميم من هذا الشكل»): soft
/// blue-grey page, white panels with thin borders, blue #3B6CF6, Cairo.
class AppColors {
  static const surface = Color(0xFFEEF0F6);
  static const panel = Color(0xFFFFFFFF);
  static const side = Color(0xFFF6F7FB);
  static const border = Color(0xFFE8EAF1);
  static const soft = Color(0xFFDFE7FF);
  static const muted = Color(0xFF7B8094);
  static const ink = Color(0xFF15171F);
  static const primary = Color(0xFF3B6CF6);
  static const success = Color(0xFF16A34A);
  static const orange = Color(0xFFEA580C);
  static const danger = Color(0xFFDC2626);
  static const whatsapp = Color(0xFF25D366);
}

ThemeData buildTheme() {
  const font = 'Cairo';
  final radius = BorderRadius.circular(10);
  OutlineInputBorder line(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: c, width: w),
  );
  final base = ThemeData.light();
  return ThemeData(
    useMaterial3: true,
    fontFamily: font,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      onPrimary: Colors.white,
      surface: AppColors.panel,
      onSurface: AppColors.ink,
      error: AppColors.danger,
    ),
    scaffoldBackgroundColor: AppColors.surface,
    textTheme: base.textTheme.apply(fontFamily: font, bodyColor: AppColors.ink, displayColor: AppColors.ink),
    cardTheme: CardThemeData(
      color: AppColors.panel,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.panel,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: line(AppColors.border),
      enabledBorder: line(AppColors.border),
      focusedBorder: line(AppColors.primary, 1.6),
      hintStyle: const TextStyle(color: AppColors.muted, fontSize: 13),
      labelStyle: const TextStyle(color: AppColors.muted),
      prefixIconColor: AppColors.muted,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 46),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: const TextStyle(fontFamily: font, fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.ink,
        backgroundColor: AppColors.panel,
        minimumSize: const Size(64, 46),
        side: const BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: const TextStyle(fontFamily: font, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.primary)),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.panel,
      selectedColor: AppColors.soft,
      showCheckmark: false,
      labelStyle: const TextStyle(fontFamily: font, color: AppColors.ink),
      side: const BorderSide(color: AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.primary : null),
      side: const BorderSide(color: AppColors.muted, width: 1.4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.primary : AppColors.border),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.panel,
      foregroundColor: AppColors.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      shape: Border(bottom: BorderSide(color: AppColors.border)),
      titleTextStyle: TextStyle(fontFamily: font, fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.panel,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppColors.soft,
      labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: font, fontSize: 12, fontWeight: FontWeight.w700)),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: AppColors.ink,
      unselectedLabelColor: AppColors.muted,
      indicatorColor: AppColors.primary,
      dividerColor: AppColors.border,
      labelStyle: TextStyle(fontFamily: font, fontWeight: FontWeight.w700),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: AppColors.panel, surfaceTintColor: Colors.transparent),
    dividerTheme: const DividerThemeData(color: AppColors.border, space: 1),
    listTileTheme: const ListTileThemeData(iconColor: AppColors.muted, textColor: AppColors.ink),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
  );
}

/// A white rounded panel with a title row (icon, «الأدوية (234)»).
class Panel extends StatelessWidget {
  final IconData? icon;
  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  const Panel({super.key, this.icon, this.title, this.trailing, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: Row(
                children: [
                  if (icon != null) ...[Icon(icon, color: AppColors.primary, size: 24), const SizedBox(width: 10)],
                  Expanded(
                    child: Text(title!, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ...children,
        ],
      ),
    );
  }
}

/// Text that is Latin (a medicine's name) inside an Arabic page.
Widget ltr(String s, {TextStyle? style, int? maxLines}) => Align(
  alignment: AlignmentDirectional.centerStart,
  child: Text(s, textDirection: TextDirection.ltr, style: style, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis),
);

String fmtQty(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toString();

/// − [number] +, the number typed at once («40») or stepped.
class QtyStepper extends StatefulWidget {
  final double value;
  final ValueChanged<double> onChanged;
  const QtyStepper({super.key, required this.value, required this.onChanged});

  @override
  State<QtyStepper> createState() => _QtyStepperState();
}

class _QtyStepperState extends State<QtyStepper> {
  late final _c = TextEditingController(text: fmtQty(widget.value));
  final _focus = FocusNode();

  @override
  void didUpdateWidget(QtyStepper old) {
    super.didUpdateWidget(old);
    final typed = double.tryParse(_c.text.replaceAll(',', '.'));
    if (!_focus.hasFocus && typed != widget.value) _c.text = fmtQty(widget.value);
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _set(double v) {
    v = v < 0 ? 0 : v;
    _c.text = fmtQty(v);
    widget.onChanged(v);
  }

  Widget _btn(IconData icon, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.side,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Icon(icon, size: 20, color: AppColors.primary),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _btn(Icons.remove_rounded, () => _set(widget.value - 1)),
        const SizedBox(width: 6),
        SizedBox(
          width: 72,
          height: 44,
          child: TextField(
            controller: _c,
            focusNode: _focus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,٠-٩]'))],
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
            decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 10)),
            onTapOutside: (_) => _focus.unfocus(),
            onTap: () => _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length),
            onChanged: (t) {
              final v = double.tryParse(t.trim().replaceAll(',', '.').replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x0660}'));
              if (v != null) widget.onChanged(v);
            },
          ),
        ),
        const SizedBox(width: 6),
        _btn(Icons.add_rounded, () => _set(widget.value + 1)),
      ],
    );
  }
}
