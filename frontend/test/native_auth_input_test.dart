import 'dart:ui_web' as ui_web;
import 'dart:js_interop';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:mysold/widgets/pin_code_input.dart';
import 'package:mysold/widgets/account_autofill_group.dart';
import 'package:web/web.dart' as web;

// Widget tests mock platform channels. Create real DOM nodes using the same
// HtmlElementView lifecycle, so browser focus/selection can be exercised.
class _Registry implements ui_web.PlatformViewRegistry {
  final elements = <int, web.HTMLElement>{};
  final hosts = <int, web.HTMLElement>{};
  @override
  Object getViewById(int viewId) => elements[viewId]!;
  @override
  bool registerViewFactory(
    String viewType,
    Function viewFactory, {
    bool isVisible = true,
  }) => true;
}

web.Element? query(String selector) {
  final direct = web.document.querySelector(selector);
  if (direct != null) return direct;
  final roots = web.document.querySelectorAll('flutter-view, flt-glass-pane');
  for (var i = 0; i < roots.length; i++) {
    final found = (roots.item(i) as web.Element).shadowRoot?.querySelector(
      selector,
    );
    if (found != null) return found;
  }
  return null;
}

void main() {
  late _Registry registry;
  setUp(() {
    registry = _Registry();
    ui_web.debugOverridePlatformViewRegistry(registry);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
          if (call.method == 'create') {
            final args = call.arguments as Map;
            final element =
                web.document.createElement(
                      (args['params'] as Map)['tagName'] as String,
                    )
                    as web.HTMLElement;
            registry.elements[args['id'] as int] = element;
            final host =
                web.document.createElement('flt-platform-view')
                    as web.HTMLElement;
            host.setAttribute('aria-hidden', 'true');
            host.appendChild(element);
            registry.hosts[args['id'] as int] = host;
            web.document.body!.appendChild(host);
          } else if (call.method == 'dispose') {
            registry.elements.remove(call.arguments as int)?.remove();
            registry.hosts.remove(call.arguments as int)?.remove();
          }
          return null;
        });
  });
  tearDown(() {
    for (final element in registry.elements.values) {
      element.remove();
    }
    for (final host in registry.hosts.values) {
      host.remove();
    }
    ui_web.debugOverridePlatformViewRegistry(null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform_views, null);
  });
  testWidgets(
    'Only opted-in sign-in fields are classified as browser passwords',
    (tester) async {
      final email = TextEditingController(text: 'alice@example.test');
      final password = TextEditingController(text: 'Test-password-123!');
      final pin = TextEditingController(text: '123456');
      final verification = TextEditingController(text: 'Current-password-123!');
      final otp = TextEditingController(text: '123456');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                authTextFormField(
                  controller: email,
                  nativeForTesting: true,
                  saveCredentials: true,
                  name: 'username',
                  autofillHints: const [AutofillHints.username],
                ),
                authTextFormField(
                  controller: password,
                  nativeForTesting: true,
                  saveCredentials: true,
                  name: 'login-password',
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                ),
                authTextFormField(
                  controller: pin,
                  nativeForTesting: true,
                  name: 'application-pin',
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  autofillHints: AccountAutofillGroup.pinHints,
                ),
                authTextFormField(
                  controller: verification,
                  nativeForTesting: true,
                  name: 'verification-only',
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                ),
                authTextFormField(
                  controller: otp,
                  nativeForTesting: true,
                  name: 'otp',
                  obscureText: true,
                  autofillHints: const [AutofillHints.oneTimeCode],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      web.HTMLInputElement input(String name) =>
          query('input[name="' + name + '"]') as web.HTMLInputElement;
      final login = input('login-password'), local = input('application-pin');
      expect(login.type, 'password');
      expect(login.autocomplete, 'current-password');
      expect(input('username').form, login.form);
      expect(local.type, 'text');
      expect(local.autocomplete, 'off');
      expect(local.getAttribute('inputmode'), 'numeric');
      expect(local.style.getPropertyValue('-webkit-text-security'), 'disc');
      expect(local.form, isNot(login.form));
      expect(local.form!.autocomplete, 'off');
      expect(input('verification-only').type, 'text');
      expect(input('verification-only').autocomplete, 'off');
      expect(input('verification-only').form, local.form);
      expect(input('otp').type, 'text');
      expect(input('otp').autocomplete, 'one-time-code');
      await tester.pumpWidget(const SizedBox());
      for (final c in [email, password, pin, verification, otp]) {
        c.dispose();
      }
    },
  );
  testWidgets(
    'Native PIN cells keep numeric editing, masking and focus without password inputs',
    (tester) async {
      debugNativeAuthInputs = true;
      addTearDown(() => debugNativeAuthInputs = null);
      final controller = TextEditingController();
      final focus = FocusNode();
      String? changed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccountAutofillGroup(
              username: 'alice@example.test',
              child: PinCodeInput(
                controller: controller,
                focusNode: focus,
                onChanged: (value) => changed = value,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final input = query('[data-mysold-native-input]') as web.HTMLInputElement;
      await tester.runAsync(() async {
        input.focus();
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(input.type, 'text');
      expect(input.autocomplete, 'off');
      expect(focus.hasFocus, true);
      expect(query('input[autocomplete=username]'), isNull);
      input.value = '12x345678';
      input.dispatchEvent(web.Event('input', web.EventInit(bubbles: true)));
      await tester.pumpAndSettle();
      expect(controller.text, '123456');
      expect(changed, '123456');
      expect(find.text('\u2022'), findsNWidgets(6));
      expect(input.style.color, 'rgba(0, 0, 0, 0)');
      await tester.runAsync(() async {
        input.blur();
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(focus.hasFocus, false);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      focus.dispose();
    },
  );
  testWidgets(
    'Native fields preserve focus, value and selection after refocusing',
    (tester) async {
      final controller = TextEditingController(text: 'Already entered');
      final form = GlobalKey<FormState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Form(
              key: form,
              child: authTextFormField(
                nativeForTesting: true,
                controller: controller,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: (value) => value!.isEmpty ? 'Required' : null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final input = query('[data-mysold-native-input]') as web.HTMLInputElement;
      expect(input.value, 'Already entered');
      expect(input.form!.method, 'post');
      expect(input.form!.action, endsWith('/api/auth/native-form'));
      // The engine adds its transparent selection rule after application CSS.
      final engineStyle = web.HTMLStyleElement()
        ..textContent = 'input::selection { background-color: transparent; }';
      web.document.head!.appendChild(engineStyle);
      addTearDown(() => engineStyle.remove());
      expect(
        web.window.getComputedStyle(input, '::selection').backgroundColor,
        'rgb(25, 103, 210)',
      );
      input.focus();
      expect(input.closest('[aria-hidden="true"]'), isNull);
      input.setSelectionRange(0, 7);
      var browserMenuReceived = false;
      final menuListener = ((web.Event _) {
        browserMenuReceived = true;
      }).toJS;
      web.document.addEventListener('contextmenu', menuListener);
      addTearDown(
        () => web.document.removeEventListener('contextmenu', menuListener),
      );
      final event = web.Event(
        'contextmenu',
        web.EventInit(bubbles: true, cancelable: true),
      );
      input.dispatchEvent(event);
      expect(event.defaultPrevented, false);
      expect(browserMenuReceived, true);
      expect(input.selectionStart, 0);
      expect(input.selectionEnd, 7);
      input.blur();
      input.focus();
      expect(web.document.activeElement, input);
      tester.view.physicalSize = const Size(800, 450);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpAndSettle();
      expect(query('[data-mysold-native-input]'), same(input));
      expect(web.document.activeElement, input);
      expect(input.selectionStart, 0);
      expect(input.selectionEnd, 7);
      input.value = 'Pasted text';
      input.dispatchEvent(web.Event('input', web.EventInit(bubbles: true)));
      await tester.pump();
      expect(controller.text, 'Pasted text');
      expect(form.currentState!.validate(), true);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'Revealing a password creates a fresh text editor without losing the value',
    (tester) async {
      final controller = TextEditingController(text: 'Example-password-123!');
      final hidden = ValueNotifier(true);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: hidden,
              builder: (_, obscure, _) => authTextFormField(
                nativeForTesting: true,
                controller: controller,
                obscureText: obscure,
                autofillHints: const [AutofillHints.newPassword],
                name: 'new-password',
                saveCredentials: true,
                decoration: const InputDecoration(labelText: 'Password'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final original =
          query('[data-mysold-native-input]') as web.HTMLInputElement;
      expect(original.type, 'password');
      hidden.value = false;
      await tester.pumpAndSettle();
      final revealed =
          query('[data-mysold-native-input]') as web.HTMLInputElement;
      expect(identical(revealed, original), false);
      expect(revealed.type, 'text');
      expect(revealed.value, controller.text);
      expect(revealed.autocomplete, 'new-password');
      revealed.focus();
      revealed.select();
      expect(revealed.selectionEnd, controller.text.length);
      revealed.value += 'x';
      revealed.dispatchEvent(web.Event('input', web.EventInit(bubbles: true)));
      expect(controller.text, 'Example-password-123!x');
      hidden.value = true;
      await tester.pumpAndSettle();
      final masked =
          query('[data-mysold-native-input]') as web.HTMLInputElement;
      expect(identical(masked, revealed), false);
      expect(masked.type, 'password');
      expect(masked.value, controller.text);
      await tester.pumpWidget(const SizedBox());
      hidden.dispose();
      controller.dispose();
    },
  );

  testWidgets('Manual TOTP text has native read-only selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: authSelectableText('JBSWY3DPEHPK3PXP', nativeForTesting: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final area =
        query('[data-mysold-native-selection]') as web.HTMLTextAreaElement;
    expect(area.readOnly, true);
    expect(
      web.window.getComputedStyle(area, '::selection').backgroundColor,
      'rgb(25, 103, 210)',
    );
    area.select();
    expect(
      area.value.substring(area.selectionStart, area.selectionEnd),
      'JBSWY3DPEHPK3PXP',
    );
    final event = web.Event(
      'contextmenu',
      web.EventInit(bubbles: true, cancelable: true),
    );
    area.dispatchEvent(event);
    expect(event.defaultPrevented, false);
  });

  testWidgets(
    'A background tap blurs the browser editor even when Flutter cancels the tap default',
    (tester) async {
      final controller = TextEditingController(text: 'Keep my draft');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: authTextFormField(
              controller: controller,
              nativeForTesting: true,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final input = query('[data-mysold-native-input]') as web.HTMLInputElement;
      final background = web.HTMLDivElement();
      background.addEventListener(
        'pointerdown',
        ((web.Event e) => e.preventDefault()).toJS,
      );
      web.document.body!.appendChild(background);
      addTearDown(() => background.remove());
      input.focus();
      input.setSelectionRange(0, 4);
      input.dispatchEvent(
        web.Event(
          'pointerdown',
          web.EventInit(bubbles: true, cancelable: true),
        ),
      );
      expect(web.document.activeElement, input);
      expect(input.selectionEnd, 4);
      background.dispatchEvent(
        web.Event(
          'pointerdown',
          web.EventInit(bubbles: true, cancelable: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(web.document.activeElement, isNot(input));
      expect(input.selectionStart, input.selectionEnd);
      expect(controller.text, 'Keep my draft');
      background.dispatchEvent(
        web.Event(
          'pointerdown',
          web.EventInit(bubbles: true, cancelable: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(web.document.activeElement, isNot(input));
      input.focus();
      expect(web.document.activeElement, input);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'Native confirmation stays visible when the keyboard resizes the view',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = TextEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 700),
                  authTextFormField(
                    nativeForTesting: true,
                    controller: controller,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirmation',
                    ),
                  ),
                  const SizedBox(height: 150),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      (query('[data-mysold-native-input]') as web.HTMLInputElement).focus();
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(390, 420);
      await tester.pumpAndSettle();
      final field = tester.getRect(find.byType(InputDecorator));
      expect(field.top, greaterThanOrEqualTo(0));
      expect(field.bottom, lessThanOrEqualTo(420));
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(SingleChildScrollView)).height, 844);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
