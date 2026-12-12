import 'package:material_ui/material_ui.dart';

const teal = Color(0xff005a55);
const tealSoft = Color(0xff6af1df);
const ink = Color(0xff142222);
const muted = Color(0xff4c6261);
const canvas = Color(0xfff4f7f7);
const border = Color(0xffd9e4e2);
const soft = Color(0xffeff3f4);
const red = Color(0xffb91c1c);
const amber = Color(0xffa65700);
const green = Color(0xff08775c);

ThemeData vectorTheme({
  Brightness brightness = Brightness.light,
  bool contrast = false,
}) {
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xff0c1820) : canvas;
  final surface = dark ? const Color(0xff152631) : Colors.white;
  final foreground = dark ? Colors.white : (contrast ? Colors.black : ink);
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: teal,
      brightness: brightness,
      primary: dark ? tealSoft : teal,
      onPrimary: dark ? navyInk : Colors.white,
      surface: surface,
      onSurface: foreground,
      onSurfaceVariant: contrast
          ? foreground
          : (dark ? const Color(0xffc1d4d8) : muted),
    ),
    fontFamily: 'Inter',
    scaffoldBackgroundColor: background,
    dividerColor: contrast
        ? (dark ? Colors.white70 : const Color(0xff526665))
        : (dark ? const Color(0xff324550) : border),
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      foregroundColor: foreground,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        minimumSize: const Size(0, 48),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: border),
      ),
    ),
  );
}

const navyInk = Color(0xff10243a);

class Brand extends StatelessWidget {
  const Brand({super.key, this.light = false, this.size = 20});
  final bool light;
  final double size;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.cloud_off_outlined,
        size: size + 3,
        color: light ? tealSoft : teal,
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          'VectorIQ',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w800,
            color: light ? Colors.white : teal,
            letterSpacing: -.65,
          ),
        ),
      ),
    ],
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color = Colors.white,
    this.stroke = border,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color, stroke;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: color,
      border: Border.all(color: stroke),
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0c183a38),
          blurRadius: 4,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(
    this.label, {
    super.key,
    this.color = teal,
    this.background = const Color(0xffe2f6f2),
    this.icon,
  });
  final String label;
  final Color color, background;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class IconTile extends StatelessWidget {
  const IconTile(
    this.icon, {
    super.key,
    this.color = teal,
    this.background = const Color(0xffddf8f3),
  });
  final IconData icon;
  final Color color, background;
  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(icon, size: 21, color: color),
  );
}

TextStyle heading(double size) => TextStyle(
  fontSize: size,
  height: 1.19,
  color: ink,
  fontWeight: FontWeight.w700,
  letterSpacing: size >= 24 ? -.7 : -.25,
);
const secondary = TextStyle(color: muted, height: 1.45);

class Photo extends StatelessWidget {
  const Photo(this.asset, {super.key, this.height, this.fit = BoxFit.cover});
  final String asset;
  final double? height;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/$asset.jpg',
    width: double.infinity,
    height: height,
    fit: fit,
    errorBuilder: (_, _, _) => ColoredBox(
      color: soft,
      child: SizedBox(
        height: height,
        child: const Center(child: Icon(Icons.image_outlined, color: teal)),
      ),
    ),
  );
}
