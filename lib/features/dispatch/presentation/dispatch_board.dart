import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../auth/domain/app_user.dart';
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
          'To pick up',
          count((d) => d.status == DispatchStatus.pendingPickup),
          Icons.inventory_2_outlined,
          StatusTone.warning,
        ),
        m(
          'Out for delivery',
          count((d) => d.status == DispatchStatus.outForDelivery),
          Icons.local_shipping_outlined,
          StatusTone.info,
        ),
        m(
          'Delivered today',
          deliveredToday,
          Icons.task_alt,
          StatusTone.success,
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
        final visible = (isOverview ? const DispatchFilter() : _filter).apply(
          data.dispatches,
        );
        final shown = isOverview ? visible.take(8).toList() : visible;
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
                        sliver: _body(context, data, shown),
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
        Text(widget.title, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text(
          '${_actor.displayName}, ${_actor.role.label.toLowerCase()}',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: context.appColors.mutedText,
          ),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, c) {
            const gap = 14.0;
            final cols = max(
              1,
              min(metrics.length, (c.maxWidth / 220).floor()),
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
        const SizedBox(height: 28),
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
                isOverview ? 'Needs action first' : 'Dispatches',
                style: theme.textTheme.titleLarge,
              ),
            ),
            if (!data.loading && data.error == null)
              Text(
                isOverview && totalCount > shownCount
                    ? 'Showing $shownCount of $totalCount'
                    : '$totalCount total',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: context.appColors.mutedText,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _body(BuildContext context, BoardData data, List<Dispatch> shown) {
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
      final filtered = _filter.isActive && widget.mode == BoardMode.all;
      return SliverToBoxAdapter(
        child: _Message(
          icon: Icons.inventory_2_outlined,
          title: filtered ? 'No dispatches match' : 'No dispatches yet',
          body: filtered
              ? 'Try a different search or clear the filters.'
              : (_actor.role.isStaff
                    ? 'Create a dispatch to start tracking a delivery.'
                    : 'Deliveries assigned to you will appear here.'),
          actionLabel: filtered ? 'Clear filters' : null,
          onAction: filtered
              ? () => setState(() => _filter = const DispatchFilter())
              : null,
        ),
      );
    }
    return SliverList.separated(
      itemCount: shown.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) => DispatchCard(
        dispatch: shown[i],
        onTap: () => showDispatchDetail(
          context,
          dispatchId: shown[i].id,
          data: widget.data,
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
