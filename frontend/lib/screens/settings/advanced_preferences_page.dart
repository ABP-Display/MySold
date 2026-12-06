import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';
import 'package:mysold/services/shake_privacy_service.dart';
import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/widgets/settings/settings_overview.dart';
import 'display_preferences.dart';

class AdvancedPreferencesPage extends StatefulWidget {
  const AdvancedPreferencesPage({super.key});
  @override
  State<AdvancedPreferencesPage> createState() =>
      _AdvancedPreferencesPageState();
}

class _AdvancedPreferencesPageState extends State<AdvancedPreferencesPage> {
  bool _requestingMotion = false;

  Future<void> _setShakeEnabled(bool value) async {
    if (_requestingMotion) return;
    final privacy = context.read<PrivacyProvider>();
    if (!value) {
      await privacy.setShakeEnabled(false);
      return;
    }
    setState(() => _requestingMotion = true);
    try {
      final allowed = await ShakePrivacyService.requestPermission();
      if (!mounted) return;
      if (allowed) {
        await privacy.setShakeEnabled(true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Le capteur de mouvement est indisponible ou son accès est refusé. Le bouton de masquage reste disponible.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _requestingMotion = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: appPageBar(
      context,
      title: Text(context.tr('Préférences avancées')),
    ),
    body: Consumer<PrivacyProvider>(
      builder: (context, privacy, _) => AdvancedPreferencesContent(
        displaySettings: Consumer<DisplayPreferences>(
          builder: (context, display, _) => SettingsSection(
            title: 'Affichage',
            icon: Icons.text_fields,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final font in [true, false]) ...[
                  Text(
                    context.tr(
                      font ? 'Taille de la police' : 'Taille de l’interface',
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      DisplayPreferences.labels[font
                          ? display.fontLevel
                          : display.interfaceLevel],
                    ),
                  ),
                  Semantics(
                    identifier: font
                        ? 'font-size-control'
                        : 'interface-size-control',
                    label: context.tr(
                      font ? 'Taille de la police' : 'Taille de l’interface',
                    ),
                    child: Slider(
                      key: ValueKey(
                        font ? 'font-size-slider' : 'interface-size-slider',
                      ),
                      min: 0,
                      max: 4,
                      divisions: 4,
                      value: (font ? display.fontLevel : display.interfaceLevel)
                          .toDouble(),
                      label: context.tr(
                        DisplayPreferences.labels[font
                            ? display.fontLevel
                            : display.interfaceLevel],
                      ),
                      semanticFormatterCallback: (value) =>
                          context.tr(DisplayPreferences.labels[value.round()]),
                      onChanged: (value) async {
                        try {
                          await display.setLevel(value.round(), font: font);
                        } catch (_) {
                          if (context.mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(context.tr('Erreur'))),
                            );
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
        hideAmounts: privacy.hideAmounts,
        shakeEnabled: privacy.shakeEnabled,
        requestingMotion: _requestingMotion,
        onHideAmounts: privacy.setHideAmounts,
        onShake: _setShakeEnabled,
      ),
    ),
  );
}
