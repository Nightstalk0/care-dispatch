import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/widgets/app_page_header.dart';
import '../auth/domain/app_user.dart';
import '../dispatch/data/dispatch_service.dart';
import '../dispatch/presentation/board_data.dart';
import '../dispatch/presentation/dispatch_widgets.dart'
    show Skeleton, formatStamp;

/// Admin-only team directory. Every mutation is independently authorized by
/// Firestore Rules and includes an immutable profile audit event.
class AdminTeamPage extends StatefulWidget {
  const AdminTeamPage({
    super.key,
    required this.service,
    required this.actor,
    required this.boardData,
  });

  final DispatchService service;
  final AppUser actor;
  final BoardData boardData;

  @override
  State<AdminTeamPage> createState() => _AdminTeamPageState();
}

class _AdminTeamPageState extends State<AdminTeamPage> {
  final _search = TextEditingController();
  late Stream<List<AppUser>> _teamStream;
  String _scope = 'all';
  String? _busyUid;
  String? _error;

  @override
  void initState() {
    super.initState();
    _teamStream = widget.service.watchTeam();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _retry() => setState(() => _teamStream = widget.service.watchTeam());

  List<AppUser> _visibleUsers(List<AppUser> users) {
    final query = _search.text.trim().toLowerCase();
    return users.where((user) {
      final matchesScope = switch (_scope) {
        'pending' => user.role == UserRole.pending,
        'drivers' => user.role == UserRole.driver,
        'dispatchers' => user.role == UserRole.dispatcher,
        'admins' => user.role == UserRole.admin,
        _ => true,
      };
      final matchesQuery =
          query.isEmpty ||
          user.displayName.toLowerCase().contains(query) ||
          user.email.toLowerCase().contains(query);
      return matchesScope && matchesQuery;
    }).toList();
  }

  Future<bool> _confirmRole(AppUser user, UserRole next) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Change team role?'),
          content: Text(
            '${user.displayName} will be assigned the ${next.label} role. '
            'Their email must also be verified before they can access dispatch data.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep current role'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm role'),
            ),
          ],
        ),
      ) ==
      true;

  Future<bool> _confirmActivation(AppUser user, bool active) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(active ? 'Activate account?' : 'Deactivate account?'),
          content: Text(
            active
                ? '${user.displayName} will regain access according to their role.'
                : '${user.displayName} will lose access immediately. Reassign any active deliveries first.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(active ? 'Activate' : 'Deactivate'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _update(
    AppUser user,
    String field,
    Object value, {
    String? success,
  }) async {
    setState(() {
      _busyUid = user.uid;
      _error = null;
    });
    try {
      await widget.service.updateTeamMember(
        actor: widget.actor,
        target: user,
        field: field,
        value: value,
      );
      if (mounted && success != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(success)));
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = _messageFor(error));
      }
    } finally {
      if (mounted) setState(() => _busyUid = null);
    }
  }

  String _messageFor(Object error) {
    if (error is StateError) return error.message;
    return 'The change could not be saved. Check your connection and admin access, then retry.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.boardData,
      builder: (context, _) => StreamBuilder<List<AppUser>>(
        stream: _teamStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _messageState(
              context,
              icon: Icons.cloud_off_outlined,
              title: 'Team directory unavailable',
              body: 'Check your connection and administrator access.',
              action: OutlinedButton.icon(
                onPressed: _retry,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                children: [
                  LinearProgressIndicator(),
                  SizedBox(height: 16),
                  _TeamLoadingSkeleton(),
                  SizedBox(height: 10),
                  _TeamLoadingSkeleton(),
                  SizedBox(height: 10),
                  _TeamLoadingSkeleton(),
                ],
              ),
            );
          }

          final users = snapshot.data!;
          final pending = users.where((u) => u.role == UserRole.pending).length;
          final activeDrivers = users
              .where((u) => u.role == UserRole.driver && u.active)
              .length;
          final driversOnShift = users
              .where((u) => u.role == UserRole.driver && u.active && u.onShift)
              .length;
          final visible = _visibleUsers(users);

          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AppPageHeader(
                        title: 'Team management',
                        subtitle:
                            'Review account access and driver availability.',
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton.outlined(
                          tooltip: 'Refresh team directory',
                          onPressed: _retry,
                          icon: const Icon(Icons.refresh),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Pending accounts stay blocked until email verification and administrator role approval are complete.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Driver assignment counts use currently loaded dispatch records.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          const gap = 10.0;
                          final cols = constraints.maxWidth < 460
                              ? 1
                              : (constraints.maxWidth < 700 ? 2 : 3);
                          final width =
                              (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              SizedBox(
                                width: width,
                                child: _TeamMetric(
                                  label: 'Pending review',
                                  value: pending,
                                  icon: Icons.hourglass_top,
                                  color: theme.colorScheme.tertiary,
                                ),
                              ),
                              SizedBox(
                                width: width,
                                child: _TeamMetric(
                                  label: 'Active drivers',
                                  value: activeDrivers,
                                  icon: Icons.local_shipping_outlined,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              SizedBox(
                                width: width,
                                child: _TeamMetric(
                                  label: 'On shift',
                                  value: driversOnShift,
                                  icon: Icons.schedule,
                                  color: theme.colorScheme.secondary,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: 'Search name or email',
                          suffixIcon: _search.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _search.clear();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.close),
                                ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _scopeChip('all', 'All (${users.length})'),
                            const SizedBox(width: 8),
                            _scopeChip('pending', 'Pending ($pending)'),
                            const SizedBox(width: 8),
                            _scopeChip('drivers', 'Drivers'),
                            const SizedBox(width: 8),
                            _scopeChip('dispatchers', 'Dispatchers'),
                            const SizedBox(width: 8),
                            _scopeChip('admins', 'Admins'),
                          ],
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        _inlineError(context, _error!),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        '${visible.length} ${visible.length == 1 ? 'account' : 'accounts'}',
                        style: theme.textTheme.labelLarge,
                      ),
                    ],
                  ),
                ),
              ),
              if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _messageState(
                    context,
                    icon: Icons.groups_outlined,
                    title: users.isEmpty
                        ? 'No accounts yet'
                        : 'No accounts match',
                    body: users.isEmpty
                        ? 'Registered accounts will appear here for administrator review.'
                        : 'Try another search or choose a different filter.',
                    action: users.isNotEmpty && _search.text.isNotEmpty
                        ? TextButton(
                            onPressed: () {
                              _search.clear();
                              setState(() {});
                            },
                            child: const Text('Clear search'),
                          )
                        : null,
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: SliverList.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) =>
                        _memberCard(visible[index]),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _scopeChip(String value, String label) => FilterChip(
    label: Text(label),
    selected: _scope == value,
    onSelected: (_) => setState(() => _scope = value),
  );

  Widget _memberCard(AppUser user) {
    final theme = Theme.of(context);
    final isSelf = user.uid == widget.actor.uid;
    final busy = _busyUid == user.uid;
    final activeAssignments = widget.boardData.dispatches
        .where(
          (dispatch) =>
              dispatch.assignedDriverId == user.uid && dispatch.status.isActive,
        )
        .length;
    final initials = user.displayName.trim().isEmpty
        ? '?'
        : user.displayName.trim()[0].toUpperCase();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(child: Text(initials)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.displayName.isEmpty
                            ? 'Unnamed account'
                            : user.displayName,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      SelectableText(
                        user.email,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (busy)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (user.role == UserRole.pending)
                  const Chip(
                    avatar: Icon(Icons.hourglass_top, size: 18),
                    label: Text('Pending approval'),
                  ),
                SizedBox(
                  width: 190,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Role',
                      isDense: true,
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<UserRole>(
                        value: user.role,
                        isExpanded: true,
                        items: [
                          for (final role in UserRole.values)
                            DropdownMenuItem(
                              value: role,
                              child: Text(role.label),
                            ),
                        ],
                        onChanged: isSelf || busy
                            ? null
                            : (role) async {
                                if (role == null || role == user.role) return;
                                if (await _confirmRole(user, role) && mounted) {
                                  await _update(
                                    user,
                                    'role',
                                    role,
                                    success:
                                        'Role updated for ${user.displayName}',
                                  );
                                }
                              },
                      ),
                    ),
                  ),
                ),
                FilterChip(
                  avatar: Icon(
                    user.active ? Icons.check_circle_outline : Icons.block,
                    size: 18,
                  ),
                  label: Text(user.active ? 'Active' : 'Deactivated'),
                  selected: user.active,
                  onSelected: isSelf || busy
                      ? null
                      : (active) async {
                          if (await _confirmActivation(user, active) &&
                              mounted) {
                            await _update(
                              user,
                              'active',
                              active,
                              success: active
                                  ? 'Account activated'
                                  : 'Account deactivated',
                            );
                          }
                        },
                ),
                if (user.role == UserRole.driver)
                  FilterChip(
                    avatar: const Icon(Icons.schedule, size: 18),
                    label: Text(user.onShift ? 'On shift' : 'Off shift'),
                    selected: user.onShift,
                    onSelected: !user.active || busy
                        ? null
                        : (onShift) => _update(
                            user,
                            'onShift',
                            onShift,
                            success: onShift
                                ? 'Driver marked on shift'
                                : 'Driver marked off shift',
                          ),
                  ),
                if (user.role == UserRole.driver)
                  Tooltip(
                    message: 'Active assignments in currently loaded dispatch records',
                    child: Chip(
                      avatar: const Icon(
                        Icons.local_shipping_outlined,
                        size: 18,
                      ),
                      label: Text('$activeAssignments active'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            _ProfileAuditHistory(service: widget.service, uid: user.uid),
            if (isSelf) ...[
              const SizedBox(height: 6),
              Text(
                'Your own administrator access is protected.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _messageState(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String body,
    Widget? action,
  }) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 38, color: theme.colorScheme.primary),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(body, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 14), action],
          ],
        ),
      ),
    );
  }

  Widget _inlineError(BuildContext context, String message) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
    ),
  );
}

class _ProfileAuditHistory extends StatefulWidget {
  const _ProfileAuditHistory({required this.service, required this.uid});

  final DispatchService service;
  final String uid;

  @override
  State<_ProfileAuditHistory> createState() => _ProfileAuditHistoryState();
}

class _ProfileAuditHistoryState extends State<_ProfileAuditHistory> {
  bool _expanded = false;

  String _value(AdminProfileAudit event, Object? value) {
    if (event.field == 'role') return UserRole.parse(value).label;
    if (event.field == 'active') {
      return value == true ? 'Active' : 'Deactivated';
    }
    if (event.field == 'onShift') {
      return value == true ? 'On shift' : 'Off shift';
    }
    return value?.toString() ?? 'Empty';
  }

  String _field(String field) => switch (field) {
    'role' => 'Role',
    'active' => 'Account access',
    'onShift' => 'Driver shift',
    'displayName' => 'Display name',
    _ => 'Profile',
  };

  @override
  Widget build(BuildContext context) => ExpansionTile(
    onExpansionChanged: (expanded) => setState(() => _expanded = expanded),
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 8),
    title: const Text('Recent access changes'),
    children: !_expanded
        ? const []
        : [
            StreamBuilder<List<AdminProfileAudit>>(
              stream: widget.service.watchAdminProfileAudit(widget.uid),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const ListTile(
                    dense: true,
                    title: Text('Change history is unavailable.'),
                  );
                }
                if (!snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: LinearProgressIndicator(),
                  );
                }
                if (snapshot.data!.isEmpty) {
                  return const ListTile(
                    dense: true,
                    title: Text('No administrator changes recorded yet.'),
                  );
                }
                return Column(
                  children: [
                    for (final event in snapshot.data!)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.history, size: 18),
                        title: Text(
                          '${_field(event.field)}: ${_value(event, event.before)} → ${_value(event, event.after)}',
                        ),
                        subtitle: Text(
                          '${event.actorName} · ${event.createdAt == null ? 'Just now' : formatStamp(event.createdAt)}',
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
  );
}

class _TeamMetric extends StatelessWidget {
  const _TeamMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 8),
          Text('$value', style: Theme.of(context).textTheme.titleLarge),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}

class _TeamLoadingSkeleton extends StatelessWidget {
  const _TeamLoadingSkeleton();

  @override
  Widget build(BuildContext context) => const Card(
    child: Padding(
      padding: EdgeInsets.all(18),
      child: Row(
        children: [
          CircleAvatar(radius: 22),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Skeleton(width: 180, height: 14),
                SizedBox(height: 10),
                Skeleton(width: 240, height: 12),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
