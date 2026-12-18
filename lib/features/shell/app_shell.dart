import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/domain/app_user.dart';
import '../auth/presentation/auth_controller.dart';
import '../dispatch/data/dispatch_service.dart';
import '../dispatch/presentation/board_data.dart';
import '../dispatch/presentation/dispatch_board.dart';
import 'admin_team_page.dart';

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon, this.builder);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function(BoardData data) builder;
}

/// Each role gets its own set of destinations.
List<_Destination> _destinationsFor(UserRole role) => switch (role) {
  UserRole.admin => [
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
    _Destination(
      'Team',
      Icons.manage_accounts_outlined,
      Icons.manage_accounts,
      (d) => AdminTeamPage(service: d.service, actor: d.actor, boardData: d),
    ),
  ],
  UserRole.dispatcher => [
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
    if (width >= 1100) {
      return Scaffold(
        body: Row(
          children: [
            _DesktopSidebar(
              user: widget.user,
              destinations: destinations,
              selectedIndex: index,
              onSelected: (i) => setState(() => _index = i),
            ),
            Expanded(child: page),
          ],
        ),
      );
    }

    final extended = !_collapsed && width >= 900;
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

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.user,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final AppUser user;
  final List<_Destination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _navy = Color(0xFF102A43);
  static const _selected = Color(0xFF1B3B5A);

  @override
  Widget build(BuildContext context) {
    final initials = user.displayName.trim().isEmpty
        ? '?'
        : user.displayName.trim()[0].toUpperCase();
    return Container(
      width: 244,
      color: _navy,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 16, 24),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.local_pharmacy_outlined,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Text(
                      'Care Dispatch',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 16, 10),
              child: Text(
                'WORKSPACE',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: .56),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.3,
                ),
              ),
            ),
            for (var i = 0; i < destinations.length; i++)
              _SidebarDestination(
                destination: destinations[i],
                selected: selectedIndex == i,
                onTap: () => onSelected(i),
              ),
            const Spacer(),
            const Divider(color: Color(0x334D6A85), height: 1),
            PopupMenuButton<String>(
              tooltip: 'Account and sign out',
              onSelected: (value) {
                if (value == 'out') {
                  context.read<AuthController>().signOut();
                }
              },
              color: const Color(0xFF173F5F),
              itemBuilder: (_) => [
                PopupMenuItem(
                  enabled: false,
                  child: SizedBox(
                    width: 190,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.displayName,
                          style: const TextStyle(color: Colors.white),
                        ),
                        Text(
                          user.email,
                          style: const TextStyle(color: Color(0xFFB8C9D8)),
                        ),
                        Text(
                          user.role.label,
                          style: const TextStyle(color: Color(0xFFB8C9D8)),
                        ),
                      ],
                    ),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'out',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.logout, color: Colors.white),
                    title: Text(
                      'Sign out',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 16, 16),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 19,
                      backgroundColor: const Color(0xFF28618D),
                      foregroundColor: Colors.white,
                      child: Text(initials),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            user.role.label,
                            style: const TextStyle(
                              color: Color(0xFFB8C9D8),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.more_horiz, color: Color(0xFFB8C9D8)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarDestination extends StatelessWidget {
  const _SidebarDestination({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
    child: Material(
      color: selected ? _DesktopSidebar._selected : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              if (selected)
                Container(
                  width: 3,
                  height: 26,
                  decoration: BoxDecoration(
                    color: const Color(0xFF63B8FF),
                    borderRadius: BorderRadius.circular(3),
                  ),
                )
              else
                const SizedBox(width: 3),
              const SizedBox(width: 12),
              Icon(
                selected ? destination.selectedIcon : destination.icon,
                size: 20,
                color: selected ? Colors.white : const Color(0xFFB8C9D8),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  destination.label,
                  style: TextStyle(
                    color: selected ? Colors.white : const Color(0xFFCBD7E2),
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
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
