import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/brand_wave.dart';
import '../../../core/widgets/app_page_header.dart';
import '../../auth/domain/app_user.dart';
import '../domain/auto_assigner.dart';
import '../domain/dispatch.dart';
import '../domain/dispatch_filter.dart';
import 'board_data.dart';
import 'dispatch_detail.dart';
import 'dispatch_widgets.dart';
import 'new_dispatch_dialog.dart';

enum BoardMode {
  /// Metrics plus the most urgent open dispatches.
  overview,

  /// Metrics, search, quick filters and the full list.
  all,
}

class DispatchBoard extends StatefulWidget {
  const DispatchBoard({
    super.key,
    required this.data,
    required this.mode,
    required this.title,
  });

  final BoardData data;
  final BoardMode mode;
  final String title;

  @override
  State<DispatchBoard> createState() => _DispatchBoardState();
}

class _DispatchBoardState extends State<DispatchBoard> {
  DispatchFilter _filter = const DispatchFilter();
  String _driverScope = 'active';

  AppUser get _actor => widget.data.actor;

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  List<MetricCard> _metrics(BoardData data) {
    final list = data.dispatches;
    final now = DateTime.now();
    int count(bool Function(Dispatch) test) => list.where(test).length;

    final deliveredToday = count(
      (d) =>
          d.status == DispatchStatus.completed &&
          d.updatedAt != null &&
          _sameDay(d.updatedAt!, now),
    );

    MetricCard m(String label, int value, IconData icon, StatusTone tone) =>
        MetricCard(
          label: label,
          value: value,
          icon: icon,
          tone: tone,
          loading: data.loading,
        );

    if (_actor.role == UserRole.driver) {
      return [
        m(
          'Assigned',
          list.length,
          Icons.assignment_outlined,
          StatusTone.neutral,
        ),
        m(
          'Active deliveries',
          count((d) => d.status.isActive),
          Icons.local_shipping_outlined,
          StatusTone.info,
        ),
        m(
          'Completed',
          count((d) => d.status == DispatchStatus.completed),
          Icons.task_alt,
          StatusTone.success,
        ),
        m(
          'Needs attention',
          count((d) => d.status == DispatchStatus.failed),
          Icons.report_problem_outlined,
          StatusTone.danger,
        ),
      ];
    }
    if (_actor.role == UserRole.dispatcher) {
      return [
        m(
          'Unassigned',
          count(
            (d) =>
                d.status == DispatchStatus.pendingPickup &&
                d.assignedDriverId == null,
          ),
          Icons.person_off_outlined,
          StatusTone.warning,
        ),
        m(
          'Awaiting pickup',
          count((d) => d.status == DispatchStatus.pendingPickup),
          Icons.inventory_2_outlined,
          StatusTone.neutral,
        ),
        m(
          'Out for delivery',
          count((d) => d.status == DispatchStatus.outForDelivery),
          Icons.delivery_dining_outlined,
          StatusTone.info,
        ),
        m(
          'Urgent / emergency',
          count(
            (d) => d.status.isActive && d.priority != DispatchPriority.routine,
          ),
          Icons.priority_high,
          StatusTone.warning,
        ),
        m(
          'Failed deliveries',
          count((d) => d.status == DispatchStatus.failed),
          Icons.report_problem_outlined,
          StatusTone.danger,
        ),
      ];
    }
    return [
      m(
        'Active dispatches',
        count((d) => d.status.isActive),
        Icons.local_shipping_outlined,
        StatusTone.info,
      ),
      m(
        'Awaiting pickup',
        count((d) => d.status == DispatchStatus.pendingPickup),
        Icons.inventory_2_outlined,
        StatusTone.warning,
      ),
      m(
        'Out for delivery',
        count((d) => d.status == DispatchStatus.outForDelivery),
        Icons.delivery_dining_outlined,
        StatusTone.info,
      ),
      m(
        'Unassigned',
        count(
          (d) =>
              d.status == DispatchStatus.pendingPickup &&
              d.assignedDriverId == null,
        ),
        Icons.person_off_outlined,
        StatusTone.neutral,
      ),
      m('Delivered today', deliveredToday, Icons.task_alt, StatusTone.success),
      m(
        'Needs attention',
        count((d) => d.status == DispatchStatus.failed),
        Icons.report_problem_outlined,
        StatusTone.danger,
      ),
      m(
        'Urgent / emergency',
        count(
          (d) => d.status.isActive && d.priority != DispatchPriority.routine,
        ),
        Icons.priority_high,
        StatusTone.warning,
      ),
    ];
  }

  Future<void> _createDispatch() async {
    final created = await showDialog<bool>(
      context: context,
      builder: (_) =>
          NewDispatchDialog(service: widget.data.service, actor: _actor),
    );
    if (created == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Dispatch created')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.data,
      builder: (context, _) {
        final data = widget.data;
        final isOverview = widget.mode == BoardMode.overview;
        final scopedDispatches = _actor.role == UserRole.driver
            ? data.dispatches.where(
                (dispatch) => switch (_driverScope) {
                  'active' => dispatch.status.isActive,
                  'history' =>
                    dispatch.status == DispatchStatus.completed ||
                        dispatch.status == DispatchStatus.failed ||
                        dispatch.status == DispatchStatus.cancelled,
                  _ => true,
                },
              )
            : data.dispatches;
        final visible = (isOverview ? const DispatchFilter() : _filter).apply(
          scopedDispatches,
        );
        final overviewItems = _actor.role == UserRole.admin
            ? (List<Dispatch>.of(visible)..sort(
                (a, b) => (b.updatedAt ?? b.createdAt ?? DateTime(0)).compareTo(
                  a.updatedAt ?? a.createdAt ?? DateTime(0),
                ),
              ))
            : visible;
        final shown = isOverview ? overviewItems.take(8).toList() : visible;
        final pharmacies =
            data.dispatches
                .map((d) => d.pharmacyLocation)
                .where((p) => p.isNotEmpty)
                .toSet()
                .toList()
              ..sort();

        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: _actor.role.isStaff
              ? FloatingActionButton.extended(
                  heroTag: null,
                  onPressed: _createDispatch,
                  icon: const Icon(Icons.add),
                  label: const Text('New dispatch'),
                )
              : null,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final pad = constraints.maxWidth >= 900 ? 32.0 : 16.0;
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(pad, 24, pad, 0),
                        sliver: SliverToBoxAdapter(
                          child: _header(
                            context,
                            data,
                            pharmacies,
                            isOverview,
                            shown.length,
                            visible.length,
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(pad, 12, pad, 96),
                        sliver: _body(context, data, shown, isOverview),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _header(
    BuildContext context,
    BoardData data,
    List<String> pharmacies,
    bool isOverview,
    int shownCount,
    int totalCount,
  ) {
    final theme = Theme.of(context);
    final metrics = _metrics(data);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isOverview)
          SizedBox(
            height: _actor.role == UserRole.driver ? 138 : 166,
            child: BrandWavePanel(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          'CARE DISPATCH',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: Colors.white.withValues(alpha: .82),
                            letterSpacing: 1.3,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _actor.role == UserRole.driver
                              ? '${_actor.onShift ? 'On shift' : 'Off shift'} · Your assigned delivery overview.'
                              : 'Good day, ${_actor.displayName}. Here is today’s operation.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: Colors.white.withValues(alpha: .9),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(
                    _actor.role == UserRole.driver
                        ? Icons.local_shipping_outlined
                        : Icons.health_and_safety_outlined,
                    size: 42,
                    color: Colors.white.withValues(alpha: .94),
                  ),
                ],
              ),
            ),
          )
        else ...[
          AppPageHeader(
            title: widget.title,
            subtitle:
                '${_actor.displayName}, ${_actor.role.label.toLowerCase()}',
          ),
        ],
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, c) {
            const gap = 14.0;
            final minMetricWidth = _actor.role == UserRole.driver ? 150 : 220;
            final cols = max(
              1,
              min(metrics.length, (c.maxWidth / minMetricWidth).floor()),
            );
            final width = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final m in metrics) SizedBox(width: width, child: m),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        Text(
          'Counts reflect ${data.dispatches.length} loaded ${data.dispatches.length == 1 ? 'record' : 'records'}${data.hasMoreDispatches ? ' (more history available in Dispatches)' : ''}.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: context.appColors.mutedText,
          ),
        ),
        if (isOverview && _actor.role.isStaff) ...[
          const SizedBox(height: 16),
          if (_actor.role == UserRole.admin) ...[
            _AdminOperationalAlerts(dispatches: data.dispatches),
            const SizedBox(height: 12),
          ],
          _DriverAvailabilityStrip(
            drivers: data.drivers,
            dispatches: data.dispatches,
          ),
        ],
        const SizedBox(height: 16),
        if (_actor.role == UserRole.driver) ...[
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'active', label: Text('Active')),
                ButtonSegment(value: 'history', label: Text('History')),
                ButtonSegment(value: 'all', label: Text('All')),
              ],
              selected: {_driverScope},
              onSelectionChanged: (value) =>
                  setState(() => _driverScope = value.first),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (!isOverview) ...[
          DispatchFilterBar(
            filter: _filter,
            pharmacies: pharmacies,
            onChanged: (f) => setState(() => _filter = f),
          ),
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                isOverview
                    ? (_actor.role == UserRole.admin
                          ? 'Recent dispatch activity'
                          : 'Needs action first')
                    : 'Dispatches',
                style: theme.textTheme.titleLarge,
              ),
            ),
            if (!data.loading && data.error == null)
              Text(
                isOverview && totalCount > shownCount
                    ? 'Showing $shownCount of $totalCount loaded'
                    : '$totalCount loaded',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: context.appColors.mutedText,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _body(
    BuildContext context,
    BoardData data,
    List<Dispatch> shown,
    bool isOverview,
  ) {
    if (data.loading) {
      return const SliverToBoxAdapter(child: DispatchListSkeleton());
    }
    if (data.error != null) {
      return SliverToBoxAdapter(
        child: _Message(
          icon: Icons.cloud_off_outlined,
          title: 'We could not load dispatches',
          body: 'Check your connection and your access, then try again.',
          actionLabel: 'Try again',
          onAction: data.retry,
        ),
      );
    }
    if (shown.isEmpty) {
      final filtered =
          (_filter.isActive || _driverScope != 'active') &&
          widget.mode == BoardMode.all;
      final driverHasNoActive =
          _actor.role == UserRole.driver &&
          _driverScope == 'active' &&
          !_filter.isActive;
      final driverHasNoHistory =
          _actor.role == UserRole.driver &&
          _driverScope == 'history' &&
          !_filter.isActive;
      final driverHasNoAssignments =
          _actor.role == UserRole.driver &&
          _driverScope == 'all' &&
          !_filter.isActive;
      return SliverToBoxAdapter(
        child: Column(
          children: [
            _Message(
              icon: Icons.inventory_2_outlined,
              title: driverHasNoActive
                  ? 'No active deliveries'
                  : driverHasNoHistory
                  ? 'No delivery history yet'
                  : driverHasNoAssignments
                  ? 'No deliveries assigned yet'
                  : filtered
                  ? 'No dispatches match yet'
                  : 'No dispatches yet',
              body: driverHasNoActive
                  ? 'New assignments appear here. Check your history for completed or failed deliveries.'
                  : driverHasNoHistory
                  ? 'Completed, failed, or cancelled deliveries will appear here.'
                  : driverHasNoAssignments
                  ? 'Your dispatcher will assign deliveries to your account.'
                  : filtered
                  ? 'Try a different search, clear the filters, or load older records.'
                  : (_actor.role.isStaff
                        ? 'Create a dispatch to start tracking a delivery.'
                        : 'Deliveries assigned to you will appear here.'),
              actionLabel: filtered ? 'Clear filters' : null,
              onAction: filtered
                  ? () => setState(() => _filter = const DispatchFilter())
                  : null,
            ),
            if (driverHasNoActive)
              TextButton.icon(
                onPressed: () => setState(() => _driverScope = 'history'),
                icon: const Icon(Icons.history),
                label: const Text('View delivery history'),
              ),
            if (driverHasNoHistory || driverHasNoAssignments)
              TextButton.icon(
                onPressed: () => setState(() => _driverScope = 'active'),
                icon: const Icon(Icons.local_shipping_outlined),
                label: const Text('View active deliveries'),
              ),
            if (!isOverview && data.hasMoreDispatches) _loadOlderButton(data),
          ],
        ),
      );
    }
    return SliverList.separated(
      itemCount: shown.length + (!isOverview && data.hasMoreDispatches ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        if (i >= shown.length) return _loadOlderButton(data);
        return DispatchCard(
          dispatch: shown[i],
          onTap: () => showDispatchDetail(
            context,
            dispatchId: shown[i].id,
            data: widget.data,
          ),
        );
      },
    );
  }

  Widget _loadOlderButton(BoardData data) {
    if (data.olderError != null) {
      return Column(
        children: [
          Text(
            'Older dispatches could not be loaded. Check your connection and retry.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: data.loadingOlder ? null : data.loadOlderDispatches,
            child: const Text('Retry loading older dispatches'),
          ),
        ],
      );
    }
    return Center(
      child: OutlinedButton.icon(
        onPressed: data.loadingOlder ? null : data.loadOlderDispatches,
        icon: data.loadingOlder
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.expand_more),
        label: Text(
          data.loadingOlder
              ? 'Loading older dispatches…'
              : 'Load older dispatches',
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(icon, size: 36, color: theme.colorScheme.primary),
          const SizedBox(height: 12),
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: context.appColors.mutedText,
            ),
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class _AdminOperationalAlerts extends StatelessWidget {
  const _AdminOperationalAlerts({required this.dispatches});

  final List<Dispatch> dispatches;

  @override
  Widget build(BuildContext context) {
    final unassigned = dispatches
        .where(
          (d) =>
              d.status == DispatchStatus.pendingPickup &&
              d.assignedDriverId == null,
        )
        .length;
    final failed = dispatches
        .where((d) => d.status == DispatchStatus.failed)
        .length;
    final emergency = dispatches
        .where(
          (d) => d.status.isActive && d.priority == DispatchPriority.emergency,
        )
        .length;
    final theme = Theme.of(context);
    final attention = failed + emergency > 0;
    final tone = context.appColors.tone(
      attention ? StatusTone.warning : StatusTone.success,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  attention
                      ? Icons.notifications_active_outlined
                      : Icons.task_alt,
                  color: tone.fg,
                ),
                const SizedBox(width: 9),
                Text('Operational alerts', style: theme.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _AlertPill(
                  label: '$failed failed',
                  tone: failed > 0 ? StatusTone.danger : StatusTone.neutral,
                ),
                _AlertPill(
                  label: '$unassigned awaiting assignment',
                  tone: unassigned > 0
                      ? StatusTone.warning
                      : StatusTone.neutral,
                ),
                _AlertPill(
                  label: '$emergency active emergency',
                  tone: emergency > 0 ? StatusTone.danger : StatusTone.neutral,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Based on loaded dispatch records.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: context.appColors.mutedText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlertPill extends StatelessWidget {
  const _AlertPill({required this.label, required this.tone});

  final String label;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors.tone(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: colors.fg, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _DriverAvailabilityStrip extends StatelessWidget {
  const _DriverAvailabilityStrip({
    required this.drivers,
    required this.dispatches,
  });

  final List<AppUser> drivers;
  final List<Dispatch> dispatches;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final onShift = drivers.where((d) => d.active && d.onShift).toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    final offShiftCount = drivers.where((d) => d.active && !d.onShift).length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.local_shipping_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Driver availability',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Text(
                  '${onShift.length} on shift · $offShiftCount off shift',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.mutedText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (onShift.isEmpty)
              Text(
                'No drivers are currently on shift.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.mutedText,
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final driver in onShift)
                    Builder(
                      builder: (context) {
                        final activeCount = dispatches
                            .where(
                              (d) =>
                                  d.assignedDriverId == driver.uid &&
                                  d.status.isActive,
                            )
                            .length;
                        final atCap =
                            activeCount >= AutoAssigner.maxActivePerDriver;
                        final tone = colors.tone(
                          atCap ? StatusTone.warning : StatusTone.success,
                        );
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: tone.bg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: tone.fg,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${driver.displayName} ($activeCount/${AutoAssigner.maxActivePerDriver})',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: tone.fg,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
