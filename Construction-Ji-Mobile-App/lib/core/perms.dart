import 'app_state.dart';
import 'db.dart';

/// Role-based access control. A person can hold several roles; the admin (Super Admin, who created the organisation) holds all of them.
/// The same matrix is enforced by the spreadsheet script (google-apps-script/Code.gs): a device never receives a record its roles
/// and assignments may not read, and the sheet refuses writes the roles may not make. Hiding screens is never the only control.
const roleLabels = <String, String>{
  'org_admin': 'Organisation Admin',
  'pm': 'Project Manager',
  'engineer': 'Site Engineer',
  'store': 'Store Keeper',
  'accountant': 'Accountant',
  'client': 'Client',
};

const roleHelp = <String, String>{
  'org_admin': 'Everything: projects, schedule, materials, labour, bills, users and reports.',
  'pm': 'All data, approvals (drawings, bills), reports.',
  'engineer': 'Progress, measurements, materials, labour and site records.',
  'store': 'Material receipts and issues.',
  'accountant': 'Subcontractor bills, client bills and payments.',
  'client': 'Own project progress, bills and drawings.',
};

/// Record types. `null` = every approved user.
const _read = <String, Set<String>?>{
  'unit': null,
  'project': {'org_admin', 'pm', 'engineer', 'store', 'accountant', 'client'},
  'task': {'org_admin', 'pm', 'engineer', 'store', 'accountant', 'client'},
  'material': {'org_admin', 'pm', 'engineer', 'store', 'accountant'},
  'labour': {'org_admin', 'pm', 'engineer', 'store', 'accountant'},
  'subbill': {'org_admin', 'pm', 'accountant'},
  'clientbill': {'org_admin', 'pm', 'accountant', 'client'},
  'siterec': {'org_admin', 'pm', 'engineer', 'store', 'accountant', 'client'},
  'drawing': {'org_admin', 'pm', 'engineer', 'store', 'accountant', 'client'},
  'settings': null, 'audit': null,
};
const _write = <String, Set<String>?>{
  'unit': {'org_admin', 'pm'},
  'project': {'org_admin', 'pm'},
  'task': {'org_admin', 'pm', 'engineer'},
  'material': {'org_admin', 'pm', 'engineer', 'store'},
  'labour': {'org_admin', 'pm', 'engineer', 'accountant'},
  'subbill': {'org_admin', 'pm', 'accountant'},
  'clientbill': {'org_admin', 'pm', 'accountant'},
  'siterec': {'org_admin', 'pm', 'engineer'},
  'drawing': {'org_admin', 'pm', 'engineer'},
  'settings': <String>{}, 'audit': null,
};

/// Types whose records belong to one branch / department (`unitId`); a person only sees the units they are assigned to.
const scopedTypes = <String>{'project', 'task', 'material', 'labour', 'subbill', 'clientbill', 'siterec', 'drawing'};
/// Types a person may always read when they created the record themselves.
const ownReadTypes = <String>{'project', 'task', 'clientbill', 'siterec', 'drawing'};
/// For these types only the listed roles see every record; anyone else with access to the type sees only the records they created
/// or that are about them (`mobile` equals their number).
const readAllRoles = <String, Set<String>>{
  'project': {'org_admin', 'pm', 'engineer', 'store', 'accountant'},
  'task': {'org_admin', 'pm', 'engineer', 'store', 'accountant'},
  'clientbill': {'org_admin', 'pm', 'accountant'},
  'siterec': {'org_admin', 'pm', 'engineer', 'store', 'accountant'},
  'drawing': {'org_admin', 'pm', 'engineer', 'store', 'accountant'}
};
/// Roles that see every unit's records of a type.
const allUnitsFor = <String, Set<String>>{
  'project': {'pm', 'engineer', 'store', 'accountant'},
  'task': {'pm', 'engineer', 'store', 'accountant'},
  'material': {'pm', 'engineer', 'store', 'accountant'},
  'labour': {'pm', 'engineer', 'store', 'accountant'},
  'subbill': {'pm', 'engineer', 'store', 'accountant'},
  'clientbill': {'pm', 'engineer', 'store', 'accountant'},
  'siterec': {'pm', 'engineer', 'store', 'accountant'},
  'drawing': {'pm', 'engineer', 'store', 'accountant'}
};

class Perms {
  static AppState get _a => AppState.instance;

  static bool _has(Set<String>? allowed) {
    if (_a.isAdmin) return true;
    if (allowed == null) return true;
    return _a.roles.any(allowed.contains);
  }

  static bool hasRole(String r) => _a.isAdmin || _a.roles.contains(r);
  static bool hasAny(Set<String> r) => _a.isAdmin || _a.roles.any(r.contains);
  static bool get seesAllUnits => _a.isAdmin || _a.roles.contains('org_admin') || _a.roles.contains('auditor');

  static bool canRead(String type) => _has(_read[type]) || ownReadTypes.contains(type);
  static bool canWrite(String type) => _has(_write[type]);

  /// Record-level rule (mirror of visible_() in Code.gs).
  static bool canSee(Rec r) {
    final t = r.type;
    if (_a.isAdmin) return true;
    if (ownReadTypes.contains(t) && r.by == _a.mobile) return true;
    if (!_has(_read[t])) return false;
    final all = readAllRoles[t];
    if (all != null && !_a.roles.any(all.contains)) {
      if (r.by != _a.mobile && r.s('mobile') != _a.mobile) return false;
    }
    if (scopedTypes.contains(t)) return _inScope(r);
    return true;
  }

  static bool _inScope(Rec r) {
    final m = r.s('unitId');
    if (m.isEmpty || seesAllUnits) return true;
    final all = allUnitsFor[r.type];
    if (all != null && _a.roles.any(all.contains)) return true;
    return _a.scope.contains(m);
  }

  static bool get manageUsers => _a.isAdmin;
  static bool get reports => _a.isAdmin || _a.roles.any(const {'org_admin', 'pm', 'engineer', 'store', 'accountant'}.contains);

  static String rolesText(List<String> r) => r.isEmpty ? roleLabels['engineer'] ?? '' : r.map((x) => roleLabels[x] ?? x).join(', ');
}
