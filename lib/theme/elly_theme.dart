import 'package:flutter/material.dart';

class EllyColors {
  // Light
  static const lightBg = Color(0xFFF8FAFC);
  static const lightCard = Color(0xFFFFFFFF);
  static const lightPrimary = Color(0xFF818CF8);
  static const lightSecondary = Color(0xFFF1F5F9);
  static const lightForeground = Color(0xFF0F172A);
  static const lightMuted = Color(0xFF64748B);
  static const lightBorder = Color(0xFFE2E8F0);

  // Dark
  static const darkBg = Color(0xFF000000);
  static const darkCard = Color(0xFF130A24);
  static const darkPrimary = Color(0xFFA78BFA);
  static const darkSecondary = Color(0xFF20103B);
  static const darkForeground = Color(0xFFFFFFFF);
  static const darkMuted = Color(0xFFD8B4FE);
  static const darkBorder = Color(0xFF2E1065);

  // Semantic / Accents
  static const success = Color(0xFF34D399);
  static const warning = Color(0xFFFBBF24);
  static const danger = Color(0xFFEF4444);
  static const purple = Color(0xFFA855F7);
  static const violet = Color(0xFF8B5CF6);
  static const fuchsia = Color(0xFFD946EF);
  static const blue = Color(0xFF3B82F6);
  static const teal = Color(0xFF14B8A6);
  static const orange = Color(0xFFF97316);
}

class EllyTheme {
  static ThemeData light() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: EllyColors.lightBg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: EllyColors.lightPrimary,
        brightness: Brightness.light,
        primary: EllyColors.lightPrimary,
        surface: EllyColors.lightCard,
        onSurface: EllyColors.lightForeground,
        error: EllyColors.danger,
      ),
      cardColor: EllyColors.lightCard,
      dividerColor: EllyColors.lightBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: EllyColors.lightForeground,
      ),
    );
  }

  static ThemeData dark() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: EllyColors.darkBg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: EllyColors.darkPrimary,
        brightness: Brightness.dark,
        primary: EllyColors.darkPrimary,
        surface: EllyColors.darkCard,
        onSurface: EllyColors.darkForeground,
        error: const Color(0xFFF0506E),
      ),
      cardColor: EllyColors.darkCard,
      dividerColor: EllyColors.darkBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: EllyColors.darkForeground,
      ),
    );
  }
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? borderColor;
  final Color? glowColor;
  final double borderRadius;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.borderColor,
    this.glowColor,
    this.borderRadius = 24,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EllyColors.darkCard : EllyColors.lightCard;
    final defaultBorder = isDark
        ? (borderColor ?? EllyColors.darkBorder).withValues(alpha: 0.7)
        : (borderColor ?? EllyColors.lightBorder);

    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: defaultBorder, width: 1),
        boxShadow: [
          if (glowColor != null)
            BoxShadow(
              color: glowColor!.withValues(alpha: isDark ? 0.25 : 0.14),
              blurRadius: 18,
              spreadRadius: 1,
            )
          else if (!isDark)
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.05),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
        ],
      ),
      child: child,
    );

    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: box,
      ),
    );
  }
}

void showEllyToast(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? EllyColors.danger : EllyColors.darkCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        duration: const Duration(seconds: 2),
      ),
    );
}
