import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DisplayPreferences extends ChangeNotifier {
  static const labels = [
    'Très petit',
    'Petit',
    'Standard',
    'Grand',
    'Très grand',
  ];
  static const interfaceFactors = [.85, .925, 1.0, 1.1, 1.2];
  static const fontFactors = [.85, .925, 1.0, 1.15, 1.3];
  int _interface = 2, _font = 2;
  Future<void> _writes = Future.value();
  int get interfaceLevel => _interface;
  int get fontLevel => _font;
  double get interfaceFactor => interfaceFactors[_interface];
  double get fontFactor => fontFactors[_font];

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _interface = (prefs.getInt('display_interface_level') ?? 2).clamp(0, 4);
    _font = (prefs.getInt('display_font_level') ?? 2).clamp(0, 4);
    notifyListeners();
  }

  Future<void> setLevel(int value, {required bool font}) {
    final level = value.clamp(0, 4);
    if (font ? _font == level : _interface == level) return _writes;
    if (font) {
      _font = level;
    } else {
      _interface = level;
    }
    notifyListeners();
    final save = _writes.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        font ? 'display_font_level' : 'display_interface_level',
        level,
      );
    });
    _writes = save.catchError((Object _) {});
    return save;
  }
}
