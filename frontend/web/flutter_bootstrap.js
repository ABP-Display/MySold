{{flutter_js}}
{{flutter_build_config}}
// Keep the themed startup cover until Flutter has painted its first frame.
window.addEventListener?.('flutter-first-frame', () => {
  // Full-page Flutter replaces the viewport meta tag during engine startup.
  // Restore content resizing afterwards so Android resizes the layout as well
  // as the visible viewport when the native input opens the keyboard.
  const viewport = document.querySelector('meta[name="viewport"]');
  if (viewport) {
    viewport.content = 'width=device-width, initial-scale=1, viewport-fit=cover, interactive-widget=resizes-content';
  }
  document.getElementById('mysold-startup')?.remove();
}, {once: true});
// Full CanvasKit includes its own text segmentation. The Chromium variant uses
// the deprecated Intl.v8BreakIterator API.
_flutter.loader.load({config: {
  canvasKitBaseUrl: '/canvaskit/',
  canvasKitVariant: 'full',
  // Engine-generated text (including obscured PIN fields) can bypass the
  // application's TextTheme fallback list. Keep its fallback fonts local too.
  fontFallbackBaseUrl: '/font-fallbacks/'
}});
