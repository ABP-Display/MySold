import 'package:web/web.dart' as web;

// Memory fallback also preserves fields during application switching when the
// browser disallows storage. sessionStorage survives reloads in the same tab.
final _drafts = <String, String>{};
String? readDraft(String name) {
  try {
    return web.window.sessionStorage.getItem('mysold.auth.$name') ??
        _drafts[name];
  } catch (_) {
    return _drafts[name];
  }
}

void writeDraft(String name, String? value) {
  if (value == null) {
    _drafts.remove(name);
  } else {
    _drafts[name] = value;
  }
  try {
    if (value == null) {
      web.window.sessionStorage.removeItem('mysold.auth.$name');
    } else {
      web.window.sessionStorage.setItem('mysold.auth.$name', value);
    }
  } catch (_) {
    // Keep the in-memory draft if storage is unavailable or full.
  }
}
