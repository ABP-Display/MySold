import 'package:mysold/widgets/app_loading_screen.dart';
import 'package:mysold/widgets/retained_page_view.dart';
import 'package:mysold/widgets/web_scroll_scope.dart';
import 'package:mysold/widgets/app_typography.dart';
import 'package:mysold/widgets/display_scale.dart';
import 'package:mysold/screens/settings/display_preferences.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/pin_lock_policy.dart';
import 'package:provider/provider.dart';

import 'package:mysold/enterPinPage.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/screens/analytics/analytics_page.dart';
import 'package:mysold/screens/month/month_manager.dart';
import 'package:mysold/screens/dashboard/dashboard.dart';
import 'package:mysold/screens/profile/profile_page.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/screens/settings/language_provider.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';
import 'package:mysold/screens/settings/theme_provider.dart';
import 'package:mysold/services/auth_service.dart';
import 'package:mysold/login_page.dart';
import 'package:mysold/register_page.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:mysold/widgets/icon_loader.dart';
import 'package:mysold/widgets/pwa_update_prompt.dart';
import 'package:mysold/widgets/app_workspace.dart';
import 'package:mysold/services/shake_privacy_service.dart';
import 'package:mysold/screens/admin/admin_page.dart';
import 'package:mysold/screens/settings/mfa_recovery_setup_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([
    initializeDateFormatting('fr', null),
    initializeDateFormatting('fr_FR', null),
    initializeDateFormatting('en', null),
    initializeDateFormatting('es', null),
    initializeDateFormatting('de', null),
    initializeDateFormatting('it', null),
    initializeDateFormatting('ja', null),
  ]);

  final currencyProvider = CurrencyProvider();
  await currencyProvider.loadCurrency();

  final languageProvider = LanguageProvider();
  await languageProvider.loadLanguage();

  final themeProvider = ThemeProvider();
  await themeProvider.loadTheme();

  final privacyProvider = PrivacyProvider();
  await privacyProvider.load();
  final displayPreferences = DisplayPreferences();
  await displayPreferences.load();

  try {
    await LocalAuth.instance.initialize();
  } catch (_) {
    final strings = AppLocalizations(languageProvider.locale);
    runApp(
      MaterialApp(
        title: 'MySold',
        debugShowCheckedModeBanner: false,
        theme: themeProvider.themeData,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off_outlined, size: 40),
                  const SizedBox(height: 16),
                  Text(
                    strings.t('Connexion à votre serveur MySold impossible.'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: main,
                    icon: const Icon(Icons.refresh),
                    label: Text(strings.t('Réessayer')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return;
  }
  if (kIsWeb) {
    IconLoader.load();
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => currencyProvider),
        ChangeNotifierProvider(create: (_) => languageProvider),
        ChangeNotifierProvider(create: (_) => themeProvider),
        ChangeNotifierProvider(create: (_) => privacyProvider),
        ChangeNotifierProvider(create: (_) => displayPreferences),
        ChangeNotifierProvider(create: (_) => UserDataProvider()),
        Provider<AuthService>(create: (_) => AuthService()),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final StreamSubscription<void> _expirySubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _expirySubscription = LocalAuth.instance.sessionExpired.listen((_) {
      if (!mounted) return;
      context.read<UserDataProvider>().setUser(null);
      _navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) LocalAuth.instance.checkExpiry();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expirySubscription.cancel();
    super.dispose();
  }

  // Theme/locale rebuilds must not resubscribe and remount an unlocked session.
  late final _authChanges = LocalAuth.instance.authStateChanges();
  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    final languageProvider = context.watch<LanguageProvider>();

    return MaterialApp(
      navigatorKey: _navigatorKey,
      // Only the session gate chooses an initial page. URL fragments cannot
      // select an administrative page or bypass registration/PIN checks.
      initialRoute: '/',
      builder: (context, child) {
        final page = PwaUpdatePrompt(
          navigatorKey: _navigatorKey,
          child: child ?? const SizedBox.shrink(),
        );
        final display = context.watch<DisplayPreferences>();
        return DisplayScale(
          interfaceFactor: display.interfaceFactor,
          fontFactor: display.fontFactor,
          child: Builder(
            builder: (context) => kIsWeb
                ? WebScrollScope(child: AppTypography.readable(context, page))
                : page,
          ),
        );
      },
      title: 'MySold',
      debugShowCheckedModeBanner: false,
      theme: themeProvider.themeData,
      locale: languageProvider.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: StreamBuilder<User?>(
        stream: _authChanges,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const AppLoadingScreen();
          }

          if (LocalAuth.instance.administrator) return const AdminPage();
          return snapshot.data == null
              ? (AuthDraft.read('route')['page'] == 'register'
                    ? const Register()
                    : const LoginPage())
              : snapshot.data!.mfaReconfigurationRequired
              ? const MfaRecoverySetupPage()
              : snapshot.data!.registrationPending
              ? const Register()
              : UserPreferencesLoader(
                  user: snapshot.data!,
                  child: const AccountEntry(),
                );
        },
      ),
    );
  }
}

class AccountEntry extends StatefulWidget {
  const AccountEntry({super.key});
  @override
  State<AccountEntry> createState() => _AccountEntryState();
}

class _AccountEntryState extends State<AccountEntry> {
  late final _profile = DocumentStore.instance
      .doc('users/${LocalAuth.instance.currentUser!.uid}')
      .get();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _profile,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done)
        return const AppLoadingScreen();
      final uid = LocalAuth.instance.currentUser?.uid;
      final unlocked = AuthDraft.read('unlocked')['uid'] == uid;
      final policy = PinLockPolicy(
        snapshot.data?.data()?['reconnectionFrequency'],
        0,
      );
      return !snapshot.hasError && unlocked && policy.frequency == 'never'
          ? const HomeScreen()
          : const EnterPinPage();
    },
  );
}

class UserPreferencesLoader extends StatefulWidget {
  final User user;
  final Widget child;

  const UserPreferencesLoader({
    super.key,
    required this.user,
    required this.child,
  });

  @override
  State<UserPreferencesLoader> createState() => _UserPreferencesLoaderState();
}

class _UserPreferencesLoaderState extends State<UserPreferencesLoader> {
  late Future<void> _loadPreferencesFuture;

  @override
  void initState() {
    super.initState();
    _loadPreferencesFuture = _loadPreferences();
  }

  @override
  void didUpdateWidget(covariant UserPreferencesLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      setState(() {
        _loadPreferencesFuture = _loadPreferences();
      });
    }
  }

  Future<void> _loadPreferences() async {
    final uid = widget.user.uid;
    context.read<UserDataProvider>().setUser(uid);
    await Future.wait([
      context.read<AuthService>().updateLastConnection(widget.user),
      context.read<ThemeProvider>().loadThemeForUser(uid),
      context.read<CurrencyProvider>().loadCurrencyForUser(uid),
      context.read<LanguageProvider>().loadLanguageForUser(uid),
      context.read<UserDataProvider>().ensureReferences(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _loadPreferencesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const AppLoadingScreen();
        }

        return widget.child;
      },
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _pageController = PageController();
  int _selectedIndex = 0;
  bool _wasInBackground = false;
  bool _isLocking = false;
  DateTime? _backgroundAt;
  final _shakeService = ShakePrivacyService();
  PrivacyProvider? _privacy;
  bool _shakeListening = false;
  bool _initialDataReady = false;
  final _initialPageReady = List.generate(4, (_) => Completer<void>());
  late final _readiness = _initialPageReady
      .map((ready) => ready.future)
      .toList();
  late final _pages = <Widget>[
    MonthManagerScreen(onInitialLoad: () => _markPageReady(0)),
    AnalyticsPage(onInitialLoad: () => _markPageReady(1)),
    DashboardScreen(onInitialLoad: () => _markPageReady(2)),
    ProfilePage(onInitialLoad: () => _markPageReady(3)),
  ];
  void _markPageReady(int index) {
    if (!_initialPageReady[index].isCompleted)
      _initialPageReady[index].complete();
  }

  void _showWorkspace() {
    if (mounted && !_initialDataReady) setState(() => _initialDataReady = true);
  }

  List<_HomeNavItem> get _navItems => const [
    _HomeNavItem(labelKey: 'Mois', icon: Icons.calendar_month_outlined),
    _HomeNavItem(labelKey: 'Stats mensuelles', icon: Icons.query_stats_rounded),
    _HomeNavItem(labelKey: 'Stats annuelles', icon: Icons.dashboard_outlined),
    _HomeNavItem(labelKey: 'Profil', icon: Icons.person_outline),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _wasInBackground = true;
      _backgroundAt ??= DateTime.now();
      return;
    }

    if (state == AppLifecycleState.resumed && _wasInBackground) {
      _wasInBackground = false;
      _lockIfNeeded();
    }
  }

  Future<void> _lockIfNeeded() async {
    if (_isLocking || !mounted) return;

    final uid = LocalAuth.instance.currentUser?.uid;
    if (uid == null) return;

    _isLocking = true;
    try {
      final doc = await DocumentStore.instance
          .collection('users')
          .doc(uid)
          .get();
      final data = doc.data() ?? {};
      final policy = PinLockPolicy(
        data['reconnectionFrequency'],
        data['lockDelayMinutes'],
      );
      final elapsed = _backgroundAt == null
          ? Duration.zero
          : DateTime.now().difference(_backgroundAt!);
      _backgroundAt = null;

      if (!policy.shouldLock(elapsed) ||
          !mounted ||
          LocalAuth.instance.currentUser?.uid != uid)
        return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const EnterPinPage()),
        (_) => false,
      );
    } finally {
      _isLocking = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final privacy = context.read<PrivacyProvider>();
    if (_privacy != privacy) {
      _privacy?.removeListener(_syncShakePreference);
      _privacy = privacy;
      privacy.addListener(_syncShakePreference);
      _syncShakePreference();
    }
  }

  void _syncShakePreference() {
    final enabled = _privacy?.shakeEnabled ?? false;
    if (enabled == _shakeListening) return;
    _shakeListening = enabled;
    if (enabled) {
      _shakeService.start(() {
        if (mounted) _privacy?.hideWithShake();
      });
    } else {
      _shakeService.stop();
    }
  }

  void _goToPage(int index) {
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final privacy = context.watch<PrivacyProvider>();
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: !_initialDataReady,
          child: ExcludeFocus(
            excluding: !_initialDataReady,
            child: AppWorkspace(
              selectedIndex: _selectedIndex,
              destinations: _navItems
                  .map((item) => WorkspaceDestination(item.labelKey, item.icon))
                  .toList(),
              onSelected: _goToPage,
              hidden: privacy.hideAmounts,
              onPrivacy: () => privacy.setHideAmounts(!privacy.hideAmounts),
              child: RetainedPageView(
                controller: _pageController,
                readiness: _readiness,
                onPrepared: _showWorkspace,
                onPageChanged: (index) {
                  if (mounted && index != _selectedIndex)
                    setState(() => _selectedIndex = index);
                },
                children: _pages,
              ),
            ),
          ),
        ),
        if (!_initialDataReady)
          const Positioned.fill(child: AppLoadingScreen()),
      ],
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _privacy?.removeListener(_syncShakePreference);
    _shakeService.stop();
    super.dispose();
  }
}

class _HomeNavItem {
  final String labelKey;
  final IconData icon;

  const _HomeNavItem({required this.labelKey, required this.icon});
}
