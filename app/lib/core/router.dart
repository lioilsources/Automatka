import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../features/auth/auth_provider.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/onboarding_screen.dart';
import '../features/auth/pair_screen.dart';
import '../features/auth/start_screen.dart';
import '../features/child/child_today_screen.dart';
import '../features/family/children_screen.dart';
import '../features/family/family_today_screen.dart';
import '../shared/shell/app_shell.dart';

part 'router.g.dart';

const _publicRoutes = {'/start', '/login', '/pair'};

/// Cílová cesta podle stavu účtu; null = zůstat. Čistá funkce kvůli testům.
@visibleForTesting
String? redirectFor(AppMode? mode, String location) {
  switch (mode) {
    case null:
      return null;
    case AppMode.signedOut:
    case AppMode.unpaired:
      return _publicRoutes.contains(location) ? null : '/start';
    case AppMode.needsFamily:
      return location == '/onboarding' ? null : '/onboarding';
    case AppMode.child:
      return location == '/child' ? null : '/child';
    case AppMode.adult:
      final wrong = _publicRoutes.contains(location) ||
          location == '/onboarding' ||
          location == '/child';
      return wrong ? '/' : null;
  }
}

@riverpod
GoRouter router(Ref ref) {
  final refresh = ValueNotifier(0);
  ref.onDispose(refresh.dispose);
  ref.listen(appModeProvider, (_, _) => refresh.value++);

  return GoRouter(
    initialLocation: '/start',
    refreshListenable: refresh,
    redirect: (context, state) =>
        redirectFor(ref.read(appModeProvider).value, state.matchedLocation),
    routes: [
      GoRoute(path: '/start', builder: (_, _) => const StartScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/pair', builder: (_, _) => const PairScreen()),
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingScreen()),
      GoRoute(path: '/child', builder: (_, _) => const ChildTodayScreen()),
      ShellRoute(
        builder: (_, _, child) => AppShell(child: child),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const FamilyTodayScreen()),
          GoRoute(path: '/children', builder: (_, _) => const ChildrenScreen()),
        ],
      ),
    ],
  );
}
