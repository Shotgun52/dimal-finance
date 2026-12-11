import 'package:material_ui/material_ui.dart';

const mint = Color(0xff65e4b2),
    ink = Color(0xff0b1019),
    coral = Color(0xffe7a284);
ThemeData financeTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(seedColor: mint, brightness: brightness)
      .copyWith(
        primary: dark ? mint : const Color(0xff096449),
        onPrimary: dark ? ink : Colors.white,
        surface: dark ? const Color(0xff131c2a) : Colors.white,
        onSurface: dark ? const Color(0xffeef3fb) : const Color(0xff14231e),
        onSurfaceVariant: dark
            ? const Color(0xff9baac0)
            : const Color(0xff52645d),
        outlineVariant: dark
            ? const Color(0xff253246)
            : const Color(0xffd5dfdc),
        error: dark ? const Color(0xffff9c9c) : const Color(0xffa53232),
      );
  final typography = ThemeData(
    brightness: brightness,
    fontFamily: 'Segoe UI',
  ).textTheme;
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: colors.outlineVariant),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: 'Segoe UI',
    textTheme: typography.copyWith(
      headlineSmall: typography.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.4,
      ),
      titleLarge: typography.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: typography.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: typography.bodyLarge?.copyWith(height: 1.45),
      bodyMedium: typography.bodyMedium?.copyWith(height: 1.4),
      labelLarge: typography.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    ),
    scaffoldBackgroundColor: dark ? ink : const Color(0xfff3f6f4),
    visualDensity: VisualDensity.standard,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xff0f1824) : const Color(0xfff4f7f6),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: colors.primary, width: 1.5),
      ),
      errorBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: colors.error),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.all(24),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      indicatorColor: colors.primary.withValues(alpha: .14),
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant, space: 1),
  );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.color});
  final Widget child;
  final Color? color;
  @override
  Widget build(BuildContext context) => Material(
    color: color ?? Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: const EdgeInsets.all(22), child: child),
  );
}
