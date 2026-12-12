import 'dart:js_interop';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

bool get useNativeAuthInputs => true;
final _fields = <_NativeAuthInputState>{};
final _nativeEditors = <web.HTMLElement>{};
JSFunction? _outsidePointerHandler;
const _formId = 'mysold-native-auth-form';
const _localFormId = 'mysold-local-input-form';
final _forms = <String, web.HTMLFormElement>{};
int _nextId = 0;
void syncNativeAuthFields() {
  for (final field in _fields.toList()) {
    field.read();
  }
}

void _ensureNativeEditingStyle() {
  const id = 'mysold-native-editing-style';
  if (web.document.getElementById(id) != null) return;
  // Flutter hides the selection of its intermediate editors with a global
  // input::selection rule. Our visible browser editors need their own paint.
  final style = web.HTMLStyleElement()
    ..id = id
    ..textContent = '''
input[data-mysold-native-input]::selection,
textarea[data-mysold-native-selection]::selection {
  background-color: #1967d2 !important;
  color: #ffffff !important;
}
''';
  web.document.head!.appendChild(style);
}

void _trackNativeEditor(web.HTMLElement element) {
  _nativeEditors.add(element);
  element.addEventListener(
    'focus',
    ((web.Event _) => _exposeNativeEditor(element)).toJS,
  );
  if (_outsidePointerHandler != null) return;
  _outsidePointerHandler = ((web.Event event) {
    final path = event.composedPath().toDart;
    for (final editor in _nativeEditors) {
      if (path.contains(editor)) {
        _exposeNativeEditor(editor);
        return;
      }
    }
    // Flutter prevents the canvas pointerdown's default action, so the browser
    // does not blur its active HTML input when the user taps the page background.
    // Do it in capture phase, without cancelling the tap or any editor gesture.
    final active = web.document.activeElement;
    if (active is web.HTMLElement && _nativeEditors.contains(active)) {
      if (active.tagName == 'INPUT') {
        final input = active as web.HTMLInputElement;
        final caret = input.selectionEnd ?? input.value.length;
        input.setSelectionRange(caret, caret);
      } else if (active.tagName == 'TEXTAREA') {
        final area = active as web.HTMLTextAreaElement;
        final caret = area.selectionEnd;
        area.setSelectionRange(caret, caret);
      }
      active.blur();
    }
  }).toJS;
  web.document.addEventListener(
    'pointerdown',
    _outsidePointerHandler,
    web.AddEventListenerOptions(capture: true),
  );
}

void _exposeNativeEditor(web.HTMLElement element) {
  // Platform views start with aria-hidden even though these are real, visible
  // form controls. Expose the editor before Chrome builds its editing menu,
  // without activating Flutter's separate canvas accessibility text editors.
  element.closest('flt-platform-view')?.removeAttribute('aria-hidden');
}

void _untrackNativeEditor(web.HTMLElement? element) {
  _nativeEditors.remove(element);
  if (_nativeEditors.isNotEmpty || _outsidePointerHandler == null) return;
  web.document.removeEventListener(
    'pointerdown',
    _outsidePointerHandler,
    web.EventListenerOptions(capture: true),
  );
  _outsidePointerHandler = null;
}

String _cssColor(Color color) {
  final value = color.toARGB32();
  return 'rgba(' +
      ((value >> 16) & 255).toString() +
      ',' +
      ((value >> 8) & 255).toString() +
      ',' +
      (value & 255).toString() +
      ',' +
      (((value >> 24) & 255) / 255).toString() +
      ')';
}

void _ensureForm(bool credentials) {
  final id = credentials ? _formId : _localFormId;
  if (_forms.containsKey(id)) return;
  final form = web.HTMLFormElement()
    ..id = id
    ..method = 'post'
    ..action = '/api/auth/native-form'
    ..autocomplete = credentials ? 'on' : 'off';
  form.style.display = 'none';
  form.addEventListener(
    'submit',
    ((web.Event event) => event.preventDefault()).toJS,
  );
  web.document.body!.appendChild(form);
  _forms[id] = form;
}

Widget nativeAuthField({
  Key? key,
  required TextField field,
  FormFieldValidator<String>? validator,
  String? name,
  String? semanticLabel,
  bool saveCredentials = false,
}) => FormField<String>(
  key: key,
  initialValue: field.controller!.text,
  enabled: field.enabled ?? true,
  validator: validator,
  builder: (state) => _NativeAuthInput(
    field: field,
    state: state,
    name: name,
    semanticLabel: semanticLabel,
    saveCredentials: saveCredentials,
  ),
);

class _NativeAuthInput extends StatefulWidget {
  final TextField field;
  final FormFieldState<String> state;
  final String? name;
  final String? semanticLabel;
  final bool saveCredentials;
  const _NativeAuthInput({
    required this.field,
    required this.state,
    this.name,
    this.semanticLabel,
    required this.saveCredentials,
  });
  @override
  State<_NativeAuthInput> createState() => _NativeAuthInputState();
}

class _NativeAuthInputState extends State<_NativeAuthInput>
    with WidgetsBindingObserver {
  final _id = 'mysold-native-input-' + (_nextId++).toString();
  web.HTMLInputElement? _input;
  bool _focused = false, _reading = false, _active = true;
  TextEditingController get _controller => widget.field.controller!;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ensureNativeEditingStyle();
    _ensureForm(widget.saveCredentials);
    _fields.add(this);
    _controller.addListener(_write);
  }

  void read() {
    final input = _input;
    if (input == null || !input.isConnected || input.disabled || _reading)
      return;
    final oldText = _controller.text;
    var value = TextEditingValue(
      text: input.value,
      selection: TextSelection(
        baseOffset: input.selectionStart ?? input.value.length,
        extentOffset: input.selectionEnd ?? input.value.length,
      ),
    );
    for (final formatter in widget.field.inputFormatters ?? []) {
      value = formatter.formatEditUpdate(_controller.value, value);
    }
    if (widget.field.maxLength case final int maximum when maximum >= 0) {
      if (value.text.length > maximum)
        value = TextEditingValue(
          text: value.text.substring(0, maximum),
          selection: TextSelection.collapsed(offset: maximum),
        );
    }
    _reading = true;
    try {
      if (_controller.value != value) _controller.value = value;
      if (widget.state.value != value.text) widget.state.didChange(value.text);
      if (input.value != value.text) {
        input.value = value.text;
        input.setSelectionRange(value.selection.start, value.selection.end);
      }
    } finally {
      _reading = false;
    }
    if (oldText != value.text) widget.field.onChanged?.call(value.text);
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focused || !_active) return;
      // The DOM cannot scroll Flutter's SingleChildScrollView. Reveal the field
      // in that scroll view after the keyboard has changed the available size.
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  void didChangeMetrics() => _reveal();

  void _write() {
    if (_reading) return;
    final input = _input;
    if (input != null && input.value != _controller.text)
      input.value = _controller.text;
    if (mounted && widget.state.value != _controller.text)
      widget.state.didChange(_controller.text);
  }

  void _configure() {
    final input = _input;
    if (input == null) return;
    final f = widget.field;
    final autocomplete = switch (f.autofillHints?.firstOrNull) {
      AutofillHints.username => 'username',
      AutofillHints.password => 'current-password',
      AutofillHints.newPassword => 'new-password',
      AutofillHints.givenName => 'given-name',
      AutofillHints.familyName => 'family-name',
      AutofillHints.telephoneNumber => 'tel',
      AutofillHints.oneTimeCode => 'one-time-code',
      _ => 'off',
    };
    // PINs and verification secrets must never acquire Chromium's persistent
    // HasBeenPasswordField classification. Mask local secrets with CSS instead.
    final type = f.obscureText && widget.saveCredentials
        ? 'password'
        : f.keyboardType == TextInputType.phone
        ? 'tel'
        : 'text';
    if (input.type != type) input.type = type;
    // Apply masking before restoring a draft value, including the first paint.
    input.style.setProperty(
      '-webkit-text-security',
      !widget.saveCredentials && f.obscureText ? 'disc' : 'none',
    );
    if (f.style?.color?.a == 0) input.style.color = 'transparent';
    input.disabled = !_active || !(f.enabled ?? true);
    input.autocomplete =
        !widget.saveCredentials &&
            (autocomplete == 'current-password' ||
                autocomplete == 'new-password')
        ? 'off'
        : autocomplete;
    input.name = widget.name ?? autocomplete;
    _ensureForm(widget.saveCredentials);
    input.setAttribute('form', widget.saveCredentials ? _formId : _localFormId);
    input.setAttribute(
      'aria-label',
      widget.semanticLabel ?? f.decoration?.labelText ?? '',
    );
    input.setAttribute(
      'autocapitalize',
      f.keyboardType == TextInputType.name ? 'words' : 'none',
    );
    input.setAttribute('inputmode', switch (f.keyboardType) {
      TextInputType.number => 'numeric',
      TextInputType.phone => 'tel',
      TextInputType.emailAddress => 'email',
      _ => 'text',
    });
    input.setAttribute(
      'enterkeyhint',
      f.textInputAction == TextInputAction.next ? 'next' : 'done',
    );
    input.spellcheck = f.autocorrect ?? true;
    if (f.maxLength case final int maximum when maximum >= 0)
      input.maxLength = maximum;
    _write();
  }

  @override
  void didUpdateWidget(covariant _NativeAuthInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.field.controller != widget.field.controller) {
      oldWidget.field.controller!.removeListener(_write);
      _controller.addListener(_write);
    }
    _configure();
  }

  void _created(Object element) {
    final input = element as web.HTMLInputElement;
    _untrackNativeEditor(_input);
    _input = input;
    input.id = _id;
    input.setAttribute('data-mysold-native-input', 'true');
    _trackNativeEditor(input);
    input.addEventListener('input', ((web.Event _) => read()).toJS);
    input.addEventListener('change', ((web.Event _) => read()).toJS);
    input.addEventListener(
      'focus',
      ((web.Event _) {
        if (!mounted) return;
        setState(() => _focused = true);
        widget.field.focusNode?.requestFocus();
        _reveal();
      }).toJS,
    );
    input.addEventListener(
      'blur',
      ((web.Event _) {
        if (!mounted) return;
        read();
        setState(() => _focused = false);
        widget.field.focusNode?.unfocus();
      }).toJS,
    );
    input.addEventListener(
      'keydown',
      ((web.KeyboardEvent event) {
        if (event.key != 'Enter' || event.isComposing) return;
        event.preventDefault();
        read();
        if (widget.field.textInputAction == TextInputAction.next) {
          var after = false;
          for (final state in _fields) {
            final candidate = state._input;
            if (after &&
                state._active &&
                candidate != null &&
                !candidate.disabled) {
              candidate.focus();
              break;
            }
            if (state == this) after = true;
          }
        } else {
          widget.field.onSubmitted?.call(_controller.text);
        }
      }).toJS,
    );
    _configure();
    final selection = _controller.selection;
    if (selection.isValid && selection.end <= input.value.length) {
      input.setSelectionRange(selection.start, selection.end);
    }
    if (mounted) setState(() {});
    if (widget.field.autofocus)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _active && !input.disabled) input.focus();
      });
  }

  @override
  Widget build(BuildContext context) {
    _active = TickerMode.valuesOf(context).enabled;
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge!.merge(widget.field.style);
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 16);
    final input = _input;
    if (input != null) {
      input.tabIndex = _active ? 0 : -1;
      input.disabled = !_active || !(widget.field.enabled ?? true);
    }
    if (!_active && _focused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_active) _input?.blur();
      });
    }
    if (input != null)
      input.style.cssText =
          'width:100%;height:100%;box-sizing:border-box;border:0;outline:0;padding:0;margin:0;'
              'background:transparent;color:' +
          _cssColor(style.color ?? theme.colorScheme.onSurface) +
          ';font-family:Roboto,Arial,sans-serif;font-size:' +
          size.toString() +
          'px;line-height:1.5;caret-color:' +
          (widget.field.showCursor == false ? 'transparent' : 'currentColor') +
          ';user-select:text;-webkit-user-select:text;touch-action:manipulation;' +
          (!widget.saveCredentials && widget.field.obscureText
              ? '-webkit-text-security:disc;'
              : '');
    final editor = InputDecorator(
      isFocused: _focused,
      isEmpty: _controller.text.isEmpty,
      decoration: (widget.field.decoration ?? const InputDecoration()).copyWith(
        enabled: widget.field.enabled,
        errorText: widget.state.errorText,
      ),
      child: SizedBox(
        height: math.max(24, size * 1.5),
        child: HtmlElementView.fromTagName(
          // Chromium remembers HasBeenPasswordField on an HTML node, including
          // in its native context menu. A revealed password needs a fresh text
          // control so that Copy is available; keep the Flutter controller.
          key: ValueKey((widget.field.obscureText, widget.saveCredentials)),
          tagName: 'input',
          onElementCreated: _created,
        ),
      ),
    );
    return widget.field.focusNode == null
        ? editor
        : Focus(
            includeSemantics: false,
            focusNode: widget.field.focusNode,
            onFocusChange: (focused) {
              if (!focused && _focused) _input?.blur();
            },
            child: editor,
          );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_write);
    _fields.remove(this);
    _untrackNativeEditor(_input);
    _input = null;
    if (_fields.isEmpty) {
      for (final form in _forms.values) {
        form.remove();
      }
      _forms.clear();
    }
    super.dispose();
  }
}

Widget nativeSelectableText(
  String text, {
  Key? key,
  TextStyle? style,
  TextAlign textAlign = TextAlign.start,
}) => _NativeSelectable(key: key, text: text, style: style, align: textAlign);

class _NativeSelectable extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final TextAlign align;
  const _NativeSelectable({
    super.key,
    required this.text,
    this.style,
    required this.align,
  });
  @override
  State<_NativeSelectable> createState() => _NativeSelectableState();
}

class _NativeSelectableState extends State<_NativeSelectable> {
  web.HTMLTextAreaElement? _area;
  @override
  void initState() {
    super.initState();
    _ensureNativeEditingStyle();
  }

  @override
  void dispose() {
    _untrackNativeEditor(_area);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 16);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = math.max(
          1,
          (constraints.maxWidth / (size * .65)).floor(),
        );
        final rows = widget.text
            .split('\n')
            .fold<int>(
              0,
              (n, line) => n + math.max(1, (line.length / columns).ceil()),
            );
        void update() {
          final area = _area;
          if (area == null) return;
          if (area.value != widget.text) area.value = widget.text;
          area.readOnly = true;
          area.setAttribute('aria-label', widget.text);
          area.setAttribute('data-mysold-native-selection', 'true');
          area.style.cssText =
              'width:100%;height:100%;box-sizing:border-box;margin:0;padding:4px;'
                  'resize:none;border:0;outline:0;background:transparent;overflow:auto;color:' +
              _cssColor(
                style.color ?? Theme.of(context).colorScheme.onSurface,
              ) +
              ';font:normal ' +
              size.toString() +
              'px/1.5 monospace;text-align:' +
              (widget.align == TextAlign.center ? 'center' : 'start') +
              ';user-select:text;-webkit-user-select:text;';
        }

        update();
        return SizedBox(
          height: math.min(360, rows * size * 1.5 + 12),
          child: HtmlElementView.fromTagName(
            tagName: 'textarea',
            onElementCreated: (element) {
              _area = element as web.HTMLTextAreaElement;
              _trackNativeEditor(_area!);
              update();
            },
          ),
        );
      },
    );
  }
}
