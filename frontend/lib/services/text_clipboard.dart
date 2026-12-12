import 'package:flutter/services.dart';
import 'text_clipboard_stub.dart'
    if (dart.library.js_interop) 'text_clipboard_web.dart'
    as platform;

Future<void> copyAppText(String text) => platform.needsBrowserFallback
    ? platform.copyBrowserText(text)
    : Clipboard.setData(ClipboardData(text: text));
