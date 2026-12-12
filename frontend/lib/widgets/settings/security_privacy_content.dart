import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';

class SecurityPrivacyContent extends StatelessWidget {
  const SecurityPrivacyContent({
    super.key,
    required this.email,
    required this.pinSummary,
    required this.mfaEnabled,
    required this.onPassword,
    required this.onPin,
    required this.onMfa,
    required this.onEmail,
    required this.onTerms,
    required this.onPrivacy,
    required this.onCookies,
    required this.onNotices,
    required this.onExport,
    required this.onImport,
    required this.onDelete,
    this.exporting = false,
    this.importing = false,
    this.deleting = false,
  });

  final String email, pinSummary;
  final bool? mfaEnabled;
  final VoidCallback onPassword,
      onPin,
      onMfa,
      onEmail,
      onTerms,
      onPrivacy,
      onCookies,
      onNotices,
      onExport,
      onImport,
      onDelete;
  final bool exporting, importing, deleting;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 920),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          Text(
            context.tr(
              'Gérez les accès à votre compte, vos documents et vos données.',
            ),
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 28),
          _Section(
            title: 'Sécurisation du compte',
            description:
                'Vos identifiants et la protection de votre application.',
            children: [
              _Action(
                icon: Icons.key_outlined,
                title: 'Mot de passe',
                subtitle: context.tr(
                  'Modifier votre mot de passe de connexion.',
                ),
                onTap: onPassword,
              ),
              _Action(
                icon: Icons.pin_outlined,
                title: 'PIN et verrouillage',
                subtitle: pinSummary,
                onTap: onPin,
              ),
              _Action(
                icon: Icons.phonelink_lock_outlined,
                title: 'Authentification à deux facteurs',
                subtitle: context.tr(switch (mfaEnabled) {
                  true => 'A2F activée · Authentificateur et codes de secours',
                  false =>
                    'A2F désactivée · Ajoutez une protection à votre compte',
                  null => 'Gérer l’authentificateur et les codes de secours.',
                }),
                onTap: onMfa,
              ),
              _Action(
                icon: Icons.alternate_email,
                title: 'E-mail de connexion',
                subtitle: email,
                onTap: onEmail,
              ),
            ],
          ),
          const SizedBox(height: 28),
          _Section(
            title: 'Documents légaux',
            description: 'Les règles et engagements de votre instance MySold.',
            children: [
              _Action(
                icon: Icons.description_outlined,
                title: 'Conditions générales d’utilisation',
                onTap: onTerms,
              ),
              _Action(
                icon: Icons.privacy_tip_outlined,
                title: 'Politique de confidentialité',
                onTap: onPrivacy,
              ),
              _Action(
                icon: Icons.cookie_outlined,
                title: 'Politique des cookies',
                onTap: onCookies,
              ),
              _Action(
                icon: Icons.info_outline,
                title: 'Mentions légales',
                onTap: onNotices,
              ),
            ],
          ),
          const SizedBox(height: 28),
          _Section(
            title: 'Mes données',
            description: 'Sauvegardez vos informations ou gérez votre compte.',
            children: [
              _Action(
                icon: Icons.download_outlined,
                title: 'Exporter mes données',
                subtitle: context.tr(
                  'CSV des données personnelles, hors comptes partagés',
                ),
                busy: exporting,
                onTap: onExport,
              ),
              _Action(
                icon: Icons.upload_file_outlined,
                title: 'Importer mes données',
                subtitle: context.tr('Restaurer un export CSV MySold'),
                busy: importing,
                onTap: onImport,
              ),
              _Action(
                icon: Icons.delete_outline,
                title: 'Supprimer mon compte',
                subtitle: context.tr(
                  'Supprime définitivement le compte et ses données.',
                ),
                destructive: true,
                busy: deleting,
                onTap: onDelete,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.description,
    required this.children,
  });
  final String title, description;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.tr(title),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                context.tr(description),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Material(
          color: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 72,
                    color: theme.colorScheme.outlineVariant,
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
    this.busy = false,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive, busy;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = destructive ? colors.error : colors.primary;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .09),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 22, color: color),
      ),
      title: Text(
        context.tr(title),
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          fontWeight: FontWeight.w600,
          color: destructive ? color : colors.onSurface,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                subtitle!,
                style: TextStyle(color: colors.onSurfaceVariant, height: 1.4),
              ),
            ),
      trailing: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(Icons.chevron_right, size: 20, color: colors.onSurfaceVariant),
      onTap: busy ? null : onTap,
    );
  }
}
