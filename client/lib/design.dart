import 'package:material_ui/material_ui.dart';

const mint = Color(0xff74e2ba),
    ink = Color(0xff0c1722),
    coral = Color(0xffe7a284);
ThemeData financeTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(seedColor: mint, brightness: brightness)
      .copyWith(
        primary: dark ? mint : const Color(0xff096449),
        surface: dark ? const Color(0xff172632) : Colors.white,
        outlineVariant: dark
            ? const Color(0xff31404b)
            : const Color(0xffd5dfdc),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: 'Segoe UI',
    scaffoldBackgroundColor: dark ? ink : const Color(0xfff3f6f4),
    visualDensity: VisualDensity.standard,
  );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.color});
  final Widget child;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: color ?? Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: child,
  );
}
