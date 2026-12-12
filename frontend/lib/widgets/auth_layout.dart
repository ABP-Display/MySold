import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/widgets/app_typography.dart';
import 'package:mysold/widgets/app_page_transitions.dart';

abstract final class AuthPalette {
  static const background = Colors.black;
  static const surface = Colors.black;
  static const field = Color(0xFF0E0E0E);
  static const story = Colors.black;
  static const border = Color(0xFF737373);
  static const accent = Color(0xFFB2CFA6);
  static const text = Color(0xFFF2F2F2);
  static const muted = Color(0xFFB8B8B8);
  static const tint = Color(0xFF1C1C1C);

  static final theme = ThemeData(
    pageTransitionsTheme: AppPageTransitions.theme,
    useMaterial3: true,
    brightness: Brightness.dark,
    fontFamily: AppTypography.family,
    fontFamilyFallback: AppTypography.fallback,
    colorScheme: const ColorScheme.dark(
      primary: accent,
      onPrimary: background,
      surface: surface,
      onSurface: text,
      secondary: accent,
      onSecondary: background,
      error: Color(0xFFFFB4AB),
      onError: Color(0xFF690005),
      outline: border,
    ),
    scaffoldBackgroundColor: background,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: field,
      labelStyle: const TextStyle(color: muted),
      helperStyle: const TextStyle(color: muted, height: 1.5),
      prefixIconColor: muted,
      suffixIconColor: muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: border, width: 1.25),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: accent, width: 2),
      ),
      errorMaxLines: 3,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: background,
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
}

class AuthBrand extends StatelessWidget {
  final double logoSize;
  final Widget? trailing;
  const AuthBrand({super.key, this.logoSize = 80, this.trailing});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      AuthLogo(size: logoSize),
      const SizedBox(width: 11),
      Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'MySold.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 23,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.8,
            ),
          ),
        ),
      ),
      if (trailing != null) ...[const SizedBox(width: 16), trailing!],
    ],
  );
}

/// The original logo, shared by authentication screens.
class AuthLogo extends StatelessWidget {
  final double size;
  const AuthLogo({super.key, this.size = 100});

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'MySold',
    child: Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size <= 80 ? 8 : 12),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: .16)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          'assets/icons/logo.png',
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        ),
      ),
    ),
  );
}

class AuthPinHeader extends StatelessWidget {
  final String title, description;
  const AuthPinHeader({
    super.key,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: AuthLogo(size: 112)),
      const SizedBox(height: 24),
      Semantics(
        header: true,
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 28,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.8,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        description,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          height: 1.6,
        ),
      ),
    ],
  );
}

/// One scrollable card shared by login and registration, including with a keyboard.
class AuthScaffold extends StatelessWidget {
  final Widget Function(BuildContext context, bool compact) formBuilder;
  final ScrollController? scrollController;
  final ThemeData? theme;
  final IconData? headerIcon;

  const AuthScaffold({
    super.key,
    required this.formBuilder,
    this.scrollController,
    this.theme,
    this.headerIcon,
  });

  @override
  Widget build(BuildContext context) => Theme(
    data: theme ?? AuthPalette.theme,
    child: Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) {
            final wide = viewport.maxWidth >= 900;
            final padding = viewport.maxWidth < 600 ? 16.0 : 32.0;
            return SingleChildScrollView(
              controller: scrollController,
              padding: EdgeInsets.all(padding),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (viewport.maxHeight - padding * 2).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 1000 : 520),
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outline,
                          width: 1.25,
                        ),
                      ),
                      child: Stack(
                        children: [
                          if (wide)
                            const Positioned.fill(
                              child: IgnorePointer(child: _AuthDivider()),
                            ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (headerIcon != null)
                                Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    wide ? 32 : 22,
                                    wide ? 32 : 22,
                                    wide ? 32 : 22,
                                    0,
                                  ),
                                  child: AuthBrand(
                                    trailing: Container(
                                      key: const ValueKey('auth-header-icon'),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(
                                        headerIcon,
                                        size: 24,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              wide
                                  ? _AuthColumns(
                                      form: formBuilder(context, false),
                                      showBrand: headerIcon == null,
                                    )
                                  : formBuilder(context, true),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// Paint the separator across the whole card, including its shared header,
/// without measuring the form's intrinsic height or intercepting input.
class _AuthDivider extends StatelessWidget {
  const _AuthDivider();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        flex: 4,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(
              right: BorderSide(
                color: Theme.of(context).colorScheme.outline,
                width: 1.25,
              ),
            ),
          ),
          child: SizedBox.expand(),
        ),
      ),
      Expanded(flex: 6, child: SizedBox()),
    ],
  );
}

class _AuthColumns extends StatelessWidget {
  final Widget form;
  final bool showBrand;
  const _AuthColumns({required this.form, this.showBrand = true});

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        flex: 4,
        child: RepaintBoundary(child: _AuthStory(showBrand: showBrand)),
      ),
      Expanded(flex: 6, child: form),
    ],
  );
}

class _AuthStory extends StatelessWidget {
  final bool showBrand;
  const _AuthStory({this.showBrand = true});

  Widget benefit(BuildContext context, IconData icon, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            context.tr(label),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 13,
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showBrand) ...[const AuthBrand(), const SizedBox(height: 64)],
        Text(
          context.tr('VOS FINANCES, SIMPLEMENT'),
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontSize: 11,
            letterSpacing: 1.4,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          context.tr('Plus de clarté.\nPlus de sérénité.'),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontFamily: AppTypography.family,
            fontSize: 38,
            height: 1.15,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          context.tr(
            'Un espace à vous pour suivre votre budget et donner forme à vos projets.',
          ),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 14,
            height: 1.7,
          ),
        ),
        const SizedBox(height: 40),
        benefit(
          context,
          Icons.account_balance_wallet_outlined,
          'Vos comptes, réunis',
        ),
        benefit(
          context,
          Icons.bar_chart_outlined,
          'Votre budget, plus lisible',
        ),
        benefit(context, Icons.trending_up, 'Vos projets, en perspective'),
        const SizedBox(height: 40),
        Text(
          context.tr('Vos données restent sur votre instance.'),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}
