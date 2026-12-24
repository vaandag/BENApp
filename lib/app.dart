import 'dart:async';

import 'package:flutter/material.dart';

import 'core/di/app_dependencies.dart';
import 'core/events/app_event.dart';
import 'core/navigation/ben_page_transitions.dart';
import 'core/theme/app_theme.dart';
import 'screens/account_entry_screen.dart';
import 'screens/ben_particle_splash_screen.dart';
import 'screens/main_screen.dart';
import 'services/auth_service.dart';

class BENApp extends StatefulWidget {
  const BENApp({super.key});

  @override
  State<BENApp> createState() => _BENAppState();
}

class _BENAppState extends State<BENApp> {
  late final AppDependencies _deps;
  bool _authenticated = false;
  BenUser? _user;
  bool _booting = true;
  bool _splashFinished = false;

  @override
  void initState() {
    super.initState();
    _deps = AppDependencies.create();
    unawaited(
      _deps.pushNotifications.initialize().then((available) async {
        if (available && AuthService.currentUser?.id != null) {
          await _deps.pushNotifications.registerForAuthenticatedUser();
        }
      }),
    );
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    var restored = false;
    try {
      restored = await _deps.auth.restoreSession();
    } catch (_) {
      // Secure storage or local preferences can fail independently of the UI.
      // Do not leave the app stuck on its splash screen; show account entry
      // without deleting a token that may become readable again on retry.
      AuthService.currentUser = null;
    }
    if (!mounted) return;
    final restoredUser = AuthService.currentUser;
    final authenticated =
        restored && restoredUser != null && restoredUser.id > 0;
    setState(() {
      _authenticated = authenticated;
      _user = authenticated ? restoredUser : null;
      _booting = false;
    });
    _deps.eventBus.publish(
      SessionChanged(
        previousUserId: null,
        currentUserId: authenticated ? restoredUser.id : null,
        reason: authenticated
            ? SessionChangeReason.restored
            : SessionChangeReason.noActiveSession,
      ),
    );
    if (authenticated) {
      unawaited(_deps.pushNotifications.registerForAuthenticatedUser());
    }
  }

  Future<void> _onAuthenticated(BenUser user) async {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus(
      disposition: UnfocusDisposition.scope,
    );
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final previousUserId = _user?.id;
    setState(() {
      _user = user;
      _authenticated = true;
    });
    _deps.eventBus.publish(
      SessionChanged(
        previousUserId: previousUserId,
        currentUserId: user.id,
        reason: SessionChangeReason.authenticated,
      ),
    );
    unawaited(_deps.pushNotifications.registerForAuthenticatedUser());
  }

  Future<void> _logout() async {
    final previousUserId = _user?.id ?? AuthService.currentUser?.id;
    await _deps.pushNotifications.unregisterForSignedOutUser();
    await _deps.auth.logout();
    if (!mounted) return;
    setState(() {
      _user = null;
      _authenticated = false;
    });
    _deps.eventBus.publish(
      SessionChanged(
        previousUserId: previousUserId,
        currentUserId: null,
        reason: SessionChangeReason.signedOut,
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_deps.pushNotifications.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget home;
    if (!_authenticated || _user == null) {
      home = AccountEntryScreen(
        auth: _deps.auth,
        onAuthenticated: _onAuthenticated,
      );
    } else {
      home = MainScreen(
        currentUser: _user,
        onLogout: _logout,
        dependencies: _deps,
      );
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'BEN',
      theme: AppTheme.dark()
          .copyWith(pageTransitionsTheme: BENPageTransitionsTheme.value),
      darkTheme: AppTheme.dark()
          .copyWith(pageTransitionsTheme: BENPageTransitionsTheme.value),
      themeMode: ThemeMode.dark,
      home: (_booting || !_splashFinished)
          ? BENParticleSplashScreen(
              isReady: !_booting,
              onFinished: () {
                if (mounted && !_splashFinished) {
                  setState(() => _splashFinished = true);
                }
              },
            )
          : home,
    );
  }
}
