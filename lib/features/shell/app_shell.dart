import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/domain/app_user.dart';
import '../auth/presentation/auth_controller.dart';
import '../dispatch/data/dispatch_service.dart';
import '../dispatch/presentation/board_data.dart';
import '../dispatch/presentation/dispatch_board.dart';

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon, this.builder);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function(BoardData data) builder;
}

/// Each role gets its own set of destinations.
List<_Destination> _destinationsFor(UserRole role) => switch (role) {
  UserRole.admin || UserRole.dispatcher => [
    _Destination(
      'Overview',
      Icons.space_dashboard_outlined,
      Icons.space_dashboard,
      (d) => DispatchBoard(
        data: d,
        mode: BoardMode.overview,
        title: 'Dispatch overview',
      ),
    ),
    _Destination(
      'Dispatches',
      Icons.local_shipping_outlined,
      Icons.local_shipping,
      (d) =>
          DispatchBoard(data: d, mode: BoardMode.all, title: 'All dispatches'),
    ),
  ],
  UserRole.driver => [
    _Destination(
      'My deliveries',
      Icons.local_shipping_outlined,
      Icons.local_shipping,
      (d) =>
          DispatchBoard(data: d, mode: BoardMode.all, title: 'My deliveries'),
    ),
  ],
  UserRole.pending => const <_Destination>[],
};

/// Put this under AuthGate. It rebuilds the whole shell (and its Firestore
/// subscriptions) if the user's role changes while they are signed in.
class SignedInRoot extends StatelessWidget {
  const SignedInRoot({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.select<AuthController, AppUser?>((a) => a.profile);
    if (user == null) return const SizedBox.shrink();
    return AppShell(key: ValueKey('${user.uid}:${user.role.name}'), user: user);
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.user});

  final AppUser user;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late final BoardData _data;
  int _index = 0;
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    _data = BoardData(
      service: context.read<DispatchService>(),
      actor: widget.user,
    );
  }

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final destinations = _destinationsFor(widget.user.role);
    if (destinations.isEmpty) return const SizedBox.shrink();
    final index = _index.clamp(0, destinations.length - 1);
    final width = MediaQuery.sizeOf(context).width;
    final multi = destinations.length > 1;

    // IndexedStack keeps each tab's filters when you switch away and back.
    final page = IndexedStack(
      index: index,
      children: [for (final d in destinations) d.builder(_data)],
    );

    // Narrow screens (and single-destination roles): app bar, plus a bottom bar when needed.
    if (width < 720 || !multi) {
      return Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              Icon(
                Icons.local_pharmacy_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Text(destinations[index].label),
            ],
          ),
          actions: [
            _AccountMenu(user: widget.user),
            const SizedBox(width: 8),
          ],
        ),
        body: page,
        bottomNavigationBar: multi
            ? NavigationBar(
                selectedIndex: index,
                onDestinationSelected: (i) => setState(() => _index = i),
                destinations: [
                  for (final d in destinations)
                    NavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: d.label,
                    ),
                ],
              )
            : null,
      );
    }

    // Wide screens: a rail that the user can collapse to icons.
    final extended = !_collapsed && width >= 1100;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: extended,
            selectedIndex: index,
            onDestinationSelected: (i) => setState(() => _index = i),
            labelType: extended
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.selected,
            leading: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 12),
              child: Column(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.local_pharmacy_outlined,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      if (extended) ...[
                        const SizedBox(width: 10),
                        Text(
                          'Care Dispatch',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ],
                  ),
                  if (width >= 1100)
                    IconButton(
                      tooltip: _collapsed ? 'Expand menu' : 'Collapse menu',
                      icon: Icon(_collapsed ? Icons.menu : Icons.menu_open),
                      onPressed: () => setState(() => _collapsed = !_collapsed),
                    ),
                ],
              ),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _AccountMenu(user: widget.user),
                ),
              ),
            ),
            destinations: [
              for (final d in destinations)
                NavigationRailDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: Text(d.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: page),
        ],
      ),
    );
  }
}

class _AccountMenu extends StatelessWidget {
  const _AccountMenu({required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    final initial = user.displayName.trim().isEmpty
        ? '?'
        : user.displayName.trim()[0].toUpperCase();
    return PopupMenuButton<String>(
      tooltip: 'Account',
      onSelected: (v) {
        if (v == 'out') context.read<AuthController>().signOut();
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user.displayName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(user.email),
              Text(user.role.label),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'out', child: Text('Sign out')),
      ],
      child: CircleAvatar(radius: 18, child: Text(initial)),
    );
  }
}
