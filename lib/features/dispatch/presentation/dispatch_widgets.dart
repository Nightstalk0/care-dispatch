import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/dispatch.dart';
import '../domain/dispatch_filter.dart';

StatusTone statusTone(DispatchStatus s) => switch (s) {
  DispatchStatus.draft => StatusTone.neutral,
  DispatchStatus.pendingPickup => StatusTone.warning,
  DispatchStatus.outForDelivery => StatusTone.info,
  DispatchStatus.completed => StatusTone.success,
  DispatchStatus.failed => StatusTone.danger,
  DispatchStatus.cancelled => StatusTone.neutral,
};

StatusTone priorityTone(DispatchPriority p) => switch (p) {
  DispatchPriority.routine => StatusTone.neutral,
  DispatchPriority.urgent => StatusTone.warning,
  DispatchPriority.emergency => StatusTone.danger,
};

String relativeTime(DateTime? t) {
  if (t == null) return 'just now';
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  if (d.inDays < 7) return '${d.inDays}d ago';
  return formatStamp(t);
}

String formatStamp(DateTime? t) {
  if (t == null) return 'Just now';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '${months[t.month - 1]} ${t.day}, $h:$m ${t.hour >= 12 ? 'pm' : 'am'}';
}

// ---------- Tags ----------

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.tone,
    this.icon,
    this.dot = false,
  });

  final String label;
  final StatusTone tone;
  final IconData? icon;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final c = context.appColors.tone(tone);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.medium,
        vertical: AppSpacing.xSmall,
      ),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: c.fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          if (icon != null) ...[
            Icon(icon, size: 14, color: c.fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: c.fg, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Status is always shown as text plus colour, never colour alone.
class StatusTag extends StatelessWidget {
  const StatusTag({super.key, required this.status});
  final DispatchStatus status;

  @override
  Widget build(BuildContext context) =>
      _Pill(label: status.label, tone: statusTone(status), dot: true);
}

class PriorityTag extends StatelessWidget {
  const PriorityTag({super.key, required this.priority});
  final DispatchPriority priority;

  @override
  Widget build(BuildContext context) => _Pill(
    label: priority.label,
    tone: priorityTone(priority),
    icon: priority == DispatchPriority.emergency
        ? Icons.priority_high
        : Icons.bolt,
  );
}

class ColdChainTag extends StatelessWidget {
  const ColdChainTag({super.key});

  @override
  Widget build(BuildContext context) => const _Pill(
    label: 'Cold chain',
    tone: StatusTone.info,
    icon: Icons.ac_unit,
  );
}

// ---------- Loading ----------

class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height = 14, this.radius = 6});

  final double? width;
  final double height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(
              base,
              base.withValues(alpha: 0.4),
              _controller.value,
            ),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        ),
      ),
    );
  }
}

class DispatchListSkeleton extends StatelessWidget {
  const DispatchListSkeleton({super.key, this.count = 4});
  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading dispatches',
      child: Column(
        children: [
          for (var i = 0; i < count; i++) ...[
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Row(
                  children: [
                    Skeleton(width: 40, height: 40, radius: 10),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Skeleton(width: 180, height: 14),
                          SizedBox(height: 10),
                          Skeleton(height: 12),
                          SizedBox(height: 8),
                          Skeleton(width: 220, height: 12),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (i < count - 1) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

// ---------- Metrics ----------

class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.tone,
    this.loading = false,
  });

  final String label;
  final int value;
  final IconData icon;
  final StatusTone tone;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.appColors.tone(tone);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.large),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(AppRadii.small),
              ),
              child: Icon(icon, color: c.fg, size: 21),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: context.appColors.mutedText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (loading)
                    const Skeleton(width: 36, height: 26)
                  else
                    // Counts up or down smoothly when live data changes.
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: value.toDouble()),
                      duration: const Duration(milliseconds: 400),
                      builder: (context, v, _) => Text(
                        '${v.round()}',
                        style: theme.textTheme.headlineSmall,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- Search and filters ----------

const _allPharmacies = '__all__';

class DispatchFilterBar extends StatefulWidget {
  const DispatchFilterBar({
    super.key,
    required this.filter,
    required this.pharmacies,
    required this.onChanged,
  });

  final DispatchFilter filter;
  final List<String> pharmacies;
  final ValueChanged<DispatchFilter> onChanged;

  @override
  State<DispatchFilterBar> createState() => _DispatchFilterBarState();
}

class _DispatchFilterBarState extends State<DispatchFilterBar> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Set<T> _toggled<T>(Set<T> current, T value) {
    final next = {...current};
    if (!next.add(value)) next.remove(value);
    return next;
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.filter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _search,
          onChanged: (v) => widget.onChanged(widget.filter.copyWith(query: v)),
          decoration: InputDecoration(
            hintText: 'Search tracking number, patient, item or address',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: f.query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _search.clear();
                      widget.onChanged(widget.filter.copyWith(query: ''));
                    },
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final s in const [
              DispatchStatus.draft,
              DispatchStatus.pendingPickup,
              DispatchStatus.outForDelivery,
              DispatchStatus.completed,
              DispatchStatus.failed,
              DispatchStatus.cancelled,
            ])
              FilterChip(
                label: Text(s.label),
                selected: f.statuses.contains(s),
                onSelected: (_) => widget.onChanged(
                  widget.filter.copyWith(
                    statuses: _toggled(widget.filter.statuses, s),
                  ),
                ),
              ),
            for (final p in const [
              DispatchPriority.urgent,
              DispatchPriority.emergency,
            ])
              FilterChip(
                label: Text(p.label),
                selected: f.priorities.contains(p),
                onSelected: (_) => widget.onChanged(
                  widget.filter.copyWith(
                    priorities: _toggled(widget.filter.priorities, p),
                  ),
                ),
              ),
            FilterChip(
              avatar: const Icon(Icons.ac_unit, size: 16),
              label: const Text('Cold chain'),
              selected: f.coldChainOnly,
              onSelected: (v) =>
                  widget.onChanged(widget.filter.copyWith(coldChainOnly: v)),
            ),
            if (widget.pharmacies.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: 'Filter by pharmacy',
                onSelected: (v) => widget.onChanged(
                  v == _allPharmacies
                      ? widget.filter.copyWith(clearPharmacy: true)
                      : widget.filter.copyWith(pharmacy: v),
                ),
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: _allPharmacies,
                    child: Text('All pharmacies'),
                  ),
                  for (final p in widget.pharmacies)
                    PopupMenuItem(value: p, child: Text(p)),
                ],
                child: Chip(
                  avatar: const Icon(Icons.storefront_outlined, size: 16),
                  label: Text(f.pharmacy ?? 'Pharmacy'),
                ),
              ),
            if (f.isActive)
              TextButton.icon(
                onPressed: () {
                  _search.clear();
                  widget.onChanged(const DispatchFilter());
                },
                icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                label: const Text('Clear filters'),
              ),
          ],
        ),
      ],
    );
  }
}

// ---------- List item ----------

class DispatchCard extends StatelessWidget {
  const DispatchCard({super.key, required this.dispatch, required this.onTap});

  final Dispatch dispatch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final d = dispatch;
    final tone = colors.tone(priorityTone(d.priority));
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.mutedText);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.large),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tone.bg,
                  borderRadius: BorderRadius.circular(AppRadii.small),
                ),
                child: Icon(
                  d.coldChain ? Icons.ac_unit : Icons.medication_outlined,
                  color: tone.fg,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          d.trackingNumber,
                          style: theme.textTheme.titleSmall,
                        ),
                        StatusTag(status: d.status),
                        if (d.priority != DispatchPriority.routine)
                          PriorityTag(priority: d.priority),
                        if (d.coldChain) const ColdChainTag(),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${d.patientName}, ${d.item}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${d.pharmacyLocation} to ${d.destination}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          d.assignedDriverName == null
                              ? Icons.person_off_outlined
                              : Icons.local_shipping_outlined,
                          size: 15,
                          color: colors.mutedText,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            d.assignedDriverName ?? 'Unassigned',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Tooltip(
                    message: 'Last updated',
                    child: Text(
                      relativeTime(d.updatedAt ?? d.createdAt),
                      style: muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Icon(Icons.chevron_right, color: colors.mutedText),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
