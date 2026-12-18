enum UserRole {
  admin('Admin'),
  dispatcher('Dispatcher'),
  driver('Driver'),
  pending('Awaiting approval');

  const UserRole(this.label);
  final String label;

  bool get isStaff => this == admin || this == dispatcher;

  /// Unknown or missing values fall back to [pending] (no access).
  static UserRole parse(Object? value) =>
      values.firstWhere((r) => r.name == value, orElse: () => pending);
}

class AppUser {
  const AppUser({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.role,
    this.active = true,
    this.onShift = false,
  });

  final String uid;
  final String email;
  final String displayName;
  final UserRole role;
  final bool active;
  final bool onShift;

  factory AppUser.fromMap(String uid, Map<String, dynamic> data) => AppUser(
    uid: uid,
    email: data['email'] as String? ?? '',
    displayName: data['displayName'] as String? ?? '',
    role: UserRole.parse(data['role']),
    active: data['active'] as bool? ?? true,
    onShift: data['onShift'] as bool? ?? false,
  );
}

class AdminProfileAudit {
  const AdminProfileAudit({
    required this.id,
    required this.actorName,
    required this.field,
    required this.before,
    required this.after,
    this.createdAt,
  });

  final String id;
  final String actorName;
  final String field;
  final Object? before;
  final Object? after;
  final DateTime? createdAt;
}
