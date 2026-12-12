import 'package:web/web.dart' as web;

bool get needsBrowserFallback => !web.window.isSecureContext;

Future<void> copyBrowserText(String text) async {
  // Compatibility fallback for a direct user-triggered copy on HTTP. Reading
  // the clipboard still belongs to the browser's native paste menu.
  final previous = web.document.activeElement;
  final area = web.HTMLTextAreaElement()
    ..value = text
    ..readOnly = true;
  area.style.cssText =
      'position:fixed;left:0;top:0;width:1px;height:1px;opacity:0;';
  web.document.body!.appendChild(area);
  try {
    area.select();
    area.setSelectionRange(0, text.length);
    if (!web.document.execCommand('copy'))
      throw StateError('Browser refused copy');
  } finally {
    area.remove();
    if (previous is web.HTMLElement && previous.isConnected) {
      previous.focus(web.FocusOptions(preventScroll: true));
    }
  }
}
