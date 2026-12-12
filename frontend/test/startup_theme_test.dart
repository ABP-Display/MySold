import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/screens/settings/theme_settings.dart';

void main() {
  test('HTML startup colors match the six application themes', () {
    final source = File('web/startup_theme.js').readAsStringSync();
    final json = RegExp(
      r'const themes = (\{[\s\S]*?\n  \});',
    ).firstMatch(source)!.group(1)!;
    final palettes = jsonDecode(json) as Map<String, dynamic>;
    expect(palettes.keys.toSet(), AppThemes.themes.keys.toSet());
    String rgb(Color color) =>
        '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
    for (final entry in AppThemes.themes.entries) {
      expect(
        palettes[entry.key]['background'],
        rgb(entry.value.scaffoldBackgroundColor),
      );
      expect(
        palettes[entry.key]['primary'],
        rgb(entry.value.colorScheme.primary),
      );
      final track = entry.value.colorScheme.outlineVariant;
      expect(
        palettes[entry.key]['track'],
        rgb(track) + (track.toARGB32() >> 24).toRadixString(16).padLeft(2, '0'),
      );
    }
  });
}
