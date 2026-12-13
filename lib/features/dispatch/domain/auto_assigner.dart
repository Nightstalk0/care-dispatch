import '../../auth/domain/app_user.dart';
import 'dispatch.dart';

/// Picks the least-loaded available driver.
///
/// Rules: only active drivers who are on shift; routine and urgent dispatches
/// skip drivers already at [maxActivePerDriver]; emergencies ignore the cap.
/// Ties break alphabetically so the result is stable.
///
/// This runs on the client for now. Two dispatchers clicking at once can pick
/// the same driver. For production, run assignment in a Cloud Function or a
/// Firestore transaction.
class AutoAssigner {
  const AutoAssigner._();

  static const int maxActivePerDriver = 5;

  static AppUser? pickDriver({
    required Dispatch dispatch,
    required List<AppUser> drivers,
    required List<Dispatch> openDispatches,
  }) {
    final candidates = drivers
        .where((d) => d.role == UserRole.driver && d.active && d.onShift)
        .toList();
    if (candidates.isEmpty) return null;

    final load = <String, int>{
      for (final d in candidates)
        d.uid: openDispatches
            .where((x) => x.assignedDriverId == d.uid && x.status.isActive)
            .length,
    };

    final eligible = dispatch.priority == DispatchPriority.emergency
        ? candidates
        : candidates.where((d) => load[d.uid]! < maxActivePerDriver).toList();
    if (eligible.isEmpty) return null;

    eligible.sort((a, b) {
      final byLoad = load[a.uid]!.compareTo(load[b.uid]!);
      return byLoad != 0 ? byLoad : a.displayName.compareTo(b.displayName);
    });
    return eligible.first;
  }
}
