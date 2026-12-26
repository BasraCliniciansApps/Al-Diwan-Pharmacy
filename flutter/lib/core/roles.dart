// security.js roles.
import 'js.dart';

const ownerUid = 'VrZUN6AMvTPMklvhlZcwKlqJciY2'; // data.js OWNER_UID

String loginKey(String n) => n.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_').replaceAll(RegExp(r'[/#?\[\]\.]'), '');

class Role {
  const Role({required this.uid, this.owner = false, this.name = '', this.perms = const {}, this.provisional = false, this.ord = 0});

  factory Role.owner(String uid) => Role(uid: uid, owner: true, name: 'المدير');

  /// Offline without a cached role: the minimum, not stored.
  factory Role.provisional(String uid) =>
      Role(uid: uid, perms: const {'sell': true, 'stockView': true}, provisional: true);

  factory Role.fromDoc(String uid, Map doc) => Role(
        uid: uid,
        name: str(doc['name']),
        ord: intOf(doc['ord']),
        perms: {
          if (doc['perms'] is Map)
            for (final e in (doc['perms'] as Map).entries) '${e.key}': truthy(e.value),
        },
      );

  final String uid;
  final bool owner;
  final String name;
  final Map<String, bool> perms;
  final bool provisional;

  /// Order of the account's creation: part of its invoice numbers.
  final int ord;

  /// Selling needs a confirmed role.
  bool get canSell => !provisional && can('sell');

  bool can(String p) => owner || perms[p] == true;

  bool get seesStock => can('stockView') || can('sell');

  Json toJson() => {'uid': uid, 'name': name, 'perms': perms, 'active': true, 'ord': ord};

  bool sameAs(Role o) =>
      uid == o.uid &&
      owner == o.owner &&
      name == o.name &&
      ord == o.ord &&
      provisional == o.provisional &&
      perms.entries.where((e) => e.value).map((e) => e.key).toSet().difference(o.perms.entries.where((e) => e.value).map((e) => e.key).toSet()).isEmpty &&
      o.perms.entries.where((e) => e.value).every((e) => perms[e.key] == true);
}
