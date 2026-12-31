import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Rodičovský shell. Dětský režim shell nemá, viz plán sekce 7.
/// Záložky Kroužky, Místa a Upozornění přibudou v MVP.
class AppShell extends StatelessWidget {
  final Widget child;
  const AppShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final onChildren =
        GoRouterState.of(context).matchedLocation.startsWith('/children');
    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: onChildren ? 1 : 0,
        onDestinationSelected: (i) => context.go(i == 0 ? '/' : '/children'),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Dnes',
          ),
          NavigationDestination(
            icon: Icon(Icons.child_care_outlined),
            selectedIcon: Icon(Icons.child_care),
            label: 'Děti',
          ),
        ],
      ),
    );
  }
}
