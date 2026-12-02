import 'package:flutter/material.dart';

/// A full-width section with a visible boundary, including in the black theme.
class AccountDetailSection extends StatelessWidget {
  const AccountDetailSection({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          colors.onSurface.withValues(alpha: .035),
          colors.surface,
        ),
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: child,
    );
  }
}
