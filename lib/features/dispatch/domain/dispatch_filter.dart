import 'package:flutter/foundation.dart';

import 'dispatch.dart';

/// Search + quick filters, applied on the client to the dispatches already
/// loaded (up to a few hundred). For larger volumes move search to a server
/// index such as Algolia or Typesense; Firestore cannot do substring search.
@immutable
class DispatchFilter {
  const DispatchFilter({
    this.query = '',
    this.statuses = const {},
    this.priorities = const {},
    this.pharmacy,
    this.coldChainOnly = false,
  });

  final String query;
  final Set<DispatchStatus> statuses;
  final Set<DispatchPriority> priorities;
  final String? pharmacy;
  final bool coldChainOnly;

  bool get isActive =>
      query.trim().isNotEmpty ||
      statuses.isNotEmpty ||
      priorities.isNotEmpty ||
      pharmacy != null ||
      coldChainOnly;

  DispatchFilter copyWith({
    String? query,
    Set<DispatchStatus>? statuses,
    Set<DispatchPriority>? priorities,
    String? pharmacy,
    bool clearPharmacy = false,
    bool? coldChainOnly,
  }) => DispatchFilter(
    query: query ?? this.query,
    statuses: statuses ?? this.statuses,
    priorities: priorities ?? this.priorities,
    pharmacy: clearPharmacy ? null : (pharmacy ?? this.pharmacy),
    coldChainOnly: coldChainOnly ?? this.coldChainOnly,
  );

  /// Filters, then sorts: open dispatches first, highest priority first,
  /// newest first within a priority.
  List<Dispatch> apply(Iterable<Dispatch> all) {
    final tokens = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    final result = all.where((d) {
      if (statuses.isNotEmpty && !statuses.contains(d.status)) return false;
      if (priorities.isNotEmpty && !priorities.contains(d.priority)) {
        return false;
      }
      if (pharmacy != null && d.pharmacyLocation != pharmacy) return false;
      if (coldChainOnly && !d.coldChain) return false;
      if (tokens.isEmpty) return true;

      final hay =
          '${d.trackingNumber} ${d.patientName} ${d.item} '
                  '${d.destination} ${d.pharmacyLocation}'
              .toLowerCase();
      final words = hay
          .split(RegExp(r'[\s,.;:/()]+'))
          .where((w) => w.isNotEmpty);
      return tokens.every(
        (t) =>
            hay.contains(t) ||
            (t.length >= 4 && words.any((w) => _withinOneEdit(t, w))),
      );
    }).toList();

    result.sort((a, b) {
      final open = (a.status.isTerminal ? 1 : 0).compareTo(
        b.status.isTerminal ? 1 : 0,
      );
      if (open != 0) return open;
      final prio = b.priority.weight.compareTo(a.priority.weight);
      if (prio != 0) return prio;
      final now = DateTime.now();
      return (b.createdAt ?? now).compareTo(a.createdAt ?? now);
    });
    return result;
  }
}

/// True when [a] and [b] differ by at most one insertion, deletion or
/// substitution. Gives light typo tolerance ("jhon" will not match, "johm" will).
bool _withinOneEdit(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var i = 0, j = 0, edits = 0;
  while (i < a.length && j < b.length) {
    if (a[i] == b[j]) {
      i++;
      j++;
      continue;
    }
    if (++edits > 1) return false;
    if (a.length > b.length) {
      i++;
    } else if (a.length < b.length) {
      j++;
    } else {
      i++;
      j++;
    }
  }
  return edits + (a.length - i) + (b.length - j) <= 1;
}
