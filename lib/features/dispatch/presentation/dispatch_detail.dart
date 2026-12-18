import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../auth/domain/app_user.dart';
import '../data/dispatch_service.dart';
import '../domain/auto_assigner.dart';
import '../domain/dispatch.dart';
import 'board_data.dart';
import 'dispatch_widgets.dart';
import 'new_dispatch_dialog.dart';

/// Dialog on wide screens, bottom sheet on narrow ones. It reads from [data],
/// so status changes made elsewhere show up live.
Future<void> showDispatchDetail(
  BuildContext context, {
  required String dispatchId,
  required BoardData data,
}) {
  final body = DispatchDetailView(dispatchId: dispatchId, data: data);
  if (MediaQuery.sizeOf(context).width >= 760) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 760),
          child: body,
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => body,
  );
}

String _actionLabel(DispatchStatus from, DispatchStatus to) => switch (to) {
  DispatchStatus.pendingPickup =>
    from == DispatchStatus.failed ? 'Retry delivery' : 'Submit for pickup',
  DispatchStatus.outForDelivery => 'Start delivery',
  DispatchStatus.completed => 'Mark delivered',
  DispatchStatus.failed => 'Mark failed',
  DispatchStatus.cancelled => 'Cancel dispatch',
  DispatchStatus.draft => 'Move to draft',
};

class DispatchDetailView extends StatefulWidget {
  const DispatchDetailView({
    super.key,
    required this.dispatchId,
    required this.data,
  });

  final String dispatchId;
  final BoardData data;

  @override
  State<DispatchDetailView> createState() => _DispatchDetailViewState();
}

class _DispatchDetailViewState extends State<DispatchDetailView> {
  late final Stream<List<AuditEvent>> _audit = widget.data.service.watchAudit(
    widget.dispatchId,
  );
  bool _busy = false;
  String? _error;

  AppUser get _actor => widget.data.actor;
  DispatchService get _service => widget.data.service;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _move(Dispatch d, DispatchStatus to) async {
    String? reason;
    if (to == DispatchStatus.failed) {
      reason = await showDialog<String>(
        context: context,
        builder: (_) => const _ReasonDialog(),
      );
      if (reason == null) return;
    } else if (to == DispatchStatus.cancelled) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cancel this dispatch?'),
          content: const Text('A cancelled dispatch cannot be reopened.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep dispatch'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel dispatch'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _run(
      () => _service.transition(
        dispatch: d,
        to: to,
        actor: _actor,
        reason: reason,
      ),
    );
  }

  Future<void> _autoAssign(Dispatch d) async {
    final pick = AutoAssigner.pickDriver(
      dispatch: d,
      drivers: widget.data.drivers,
      openDispatches: widget.data.dispatches,
    );
    if (pick == null) {
      setState(
        () => _error =
            'No driver is available. Check that drivers are on shift and under their limit of '
            '${AutoAssigner.maxActivePerDriver} active deliveries.',
      );
      return;
    }
    await _run(() => _service.assign(dispatch: d, driver: pick, actor: _actor));
  }

  Future<void> _editDraft(Dispatch d) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          NewDispatchDialog(service: _service, actor: _actor, draftToEdit: d),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Draft changes saved')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.data,
      builder: (context, _) {
        Dispatch? found;
        for (final x in widget.data.dispatches) {
          if (x.id == widget.dispatchId) {
            found = x;
            break;
          }
        }
        if (found == null) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Text('This dispatch is no longer available.'),
          );
        }
        return _content(context, found);
      },
    );
  }

  Widget _content(BuildContext context, Dispatch d) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final isStaff = _actor.role.isStaff;
    final isMine = d.assignedDriverId == _actor.uid;
    final Set<DispatchStatus> moves = isStaff
        ? d.status.next
        : (_actor.role == UserRole.driver && isMine
              ? d.status.driverNext
              : const <DispatchStatus>{});

    Widget moveButton(DispatchStatus to) {
      final destructive =
          to == DispatchStatus.failed || to == DispatchStatus.cancelled;
      final label = _actionLabel(d.status, to);
      final onPressed = _busy ? null : () => _move(d, to);
      return destructive
          ? OutlinedButton(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              child: Text(label),
            )
          : FilledButton(onPressed: onPressed, child: Text(label));
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    d.trackingNumber,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh dispatch details',
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          final refreshed = await widget.data.refreshDispatch(
                            d.id,
                          );
                          if (refreshed == null) {
                            throw StateError(
                              'This dispatch is no longer available to your account.',
                            );
                          }
                        }),
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                StatusTag(status: d.status),
                if (d.priority != DispatchPriority.routine)
                  PriorityTag(priority: d.priority),
                if (d.coldChain) const ColdChainTag(),
              ],
            ),
            if (_busy) ...[
              const SizedBox(height: 12),
              Semantics(
                label: 'Updating dispatch',
                child: LinearProgressIndicator(minHeight: 3),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
            ],
            if (moves.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final m in moves) moveButton(m)],
              ),
            ],
            if (isStaff && d.status == DispatchStatus.draft) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _editDraft(d),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit draft details'),
              ),
            ],
            if (d.coldChain) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.info.bg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.ac_unit, size: 18, color: colors.info.fg),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Keep temperature-controlled during transport and confirm storage at handover.',
                        style: TextStyle(color: colors.info.fg),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            _Section(
              title: 'Patient',
              children: [
                _InfoRow(
                  icon: Icons.person_outline,
                  label: 'Recipient',
                  value: d.patientName,
                ),
              ],
            ),
            _Section(
              title: 'Pickup',
              children: [
                _InfoRow(
                  icon: Icons.storefront_outlined,
                  label: 'Pharmacy',
                  value: d.pharmacyLocation,
                ),
              ],
            ),
            _Section(
              title: 'Destination',
              children: [
                _InfoRow(
                  icon: Icons.place_outlined,
                  label: 'Deliver to',
                  value: d.destination,
                ),
              ],
            ),
            _Section(
              title: 'Medication and supplies',
              children: [
                _InfoRow(
                  icon: Icons.medication_outlined,
                  label: 'Items',
                  value: d.item,
                ),
              ],
            ),
            _Section(
              title: 'Courier',
              children: [
                _InfoRow(
                  icon: Icons.local_shipping_outlined,
                  label: 'Assigned to',
                  value: d.assignedDriverName ?? 'Unassigned',
                ),
                if (isStaff && !d.status.isTerminal) _assignControls(d),
              ],
            ),
            if (d.status == DispatchStatus.failed &&
                (d.failureReason ?? '').isNotEmpty)
              _Section(
                title: 'Failure reason',
                children: [Text(d.failureReason!)],
              ),
            if ((d.notes ?? '').isNotEmpty)
              _Section(title: 'Notes', children: [Text(d.notes!)]),
            _Section(
              title: 'History',
              children: [_Timeline(stream: _audit)],
            ),
          ],
        ),
      ),
    );
  }

  Widget _assignControls(Dispatch d) {
    final drivers =
        widget.data.drivers.where((u) => u.active && u.onShift).toList()
          ..sort((a, b) => a.displayName.compareTo(b.displayName));
    final activeCounts = <String, int>{
      for (final u in drivers)
        u.uid: widget.data.dispatches
            .where((x) => x.assignedDriverId == u.uid && x.status.isActive)
            .length,
    };
    final isEmergency = d.priority == DispatchPriority.emergency;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          PopupMenuButton<AppUser>(
            enabled: !_busy && drivers.isNotEmpty,
            tooltip: 'Choose a driver',
            onSelected: (u) => _run(
              () => _service.assign(dispatch: d, driver: u, actor: _actor),
            ),
            itemBuilder: (_) => [
              PopupMenuItem<AppUser>(
                enabled: false,
                child: Text(
                  isEmergency
                      ? 'On-shift drivers · emergency may exceed the limit'
                      : 'On-shift drivers · routine/urgent limit ${AutoAssigner.maxActivePerDriver}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              for (final u in drivers)
                _driverMenuItem(
                  driver: u,
                  load: activeCounts[u.uid] ?? 0,
                  allowOverCapacity: isEmergency || d.assignedDriverId == u.uid,
                ),
            ],
            child: Chip(
              avatar: const Icon(Icons.person_add_alt_outlined, size: 18),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    drivers.isEmpty ? 'No on-shift drivers' : 'Choose driver',
                  ),
                  const Icon(Icons.arrow_drop_down, size: 20),
                ],
              ),
            ),
          ),
          if (d.assignedDriverId == null)
            TextButton.icon(
              onPressed: _busy ? null : () => _autoAssign(d),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('Auto-assign'),
            ),
          if (drivers.isNotEmpty)
            SizedBox(
              width: double.infinity,
              child: Text(
                'Workload is based on currently loaded dispatches. The server '
                'applies the authoritative limit; emergency deliveries may '
                'exceed it.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  PopupMenuItem<AppUser> _driverMenuItem({
    required AppUser driver,
    required int load,
    required bool allowOverCapacity,
  }) {
    final atCap = !allowOverCapacity && load >= AutoAssigner.maxActivePerDriver;
    return PopupMenuItem<AppUser>(
      value: driver,
      enabled: !atCap,
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            child: Text(
              driver.displayName.trim().isEmpty
                  ? '?'
                  : driver.displayName.trim()[0].toUpperCase(),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  driver.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '$load/${AutoAssigner.maxActivePerDriver} active${atCap ? ' · At capacity' : ' · On shift'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final muted = context.appColors.mutedText;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: muted),
          const SizedBox(width: 10),
          SizedBox(
            width: 84,
            child: Text(label, style: TextStyle(color: muted)),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.stream});
  final Stream<List<AuditEvent>> stream;

  String _title(AuditEvent e) => switch (e.type) {
    'created' => 'Created as ${DispatchStatus.parse(e.to).label}',
    'status_changed' =>
      '${DispatchStatus.parse(e.from).label} to ${DispatchStatus.parse(e.to).label}',
    'assigned' =>
      'Assigned to ${e.to ?? 'a driver'}'
          '${e.from == null ? '' : ' (was ${e.from})'}',
    'details_updated' => 'Draft details updated',
    _ => 'Updated',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.appColors.mutedText;
    return StreamBuilder<List<AuditEvent>>(
      stream: stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return Text(
            'History is unavailable right now.',
            style: TextStyle(color: muted),
          );
        }
        if (!snap.hasData) {
          return const Column(
            children: [
              Skeleton(height: 14),
              SizedBox(height: 10),
              Skeleton(height: 14),
            ],
          );
        }
        final events = snap.data!;
        if (events.isEmpty) {
          return Text('No history yet.', style: TextStyle(color: muted));
        }
        return Column(
          children: [
            for (final e in events)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _title(e),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${e.actorName}${e.actorRole.isEmpty ? '' : ' (${e.actorRole})'}, ${formatStamp(e.createdAt)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                          if ((e.note ?? '').isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                e.note!,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog();

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Why did the delivery fail?'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 300,
        maxLines: 3,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          hintText: 'For example: nobody home, wrong address',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _controller.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Mark failed'),
        ),
      ],
    );
  }
}
