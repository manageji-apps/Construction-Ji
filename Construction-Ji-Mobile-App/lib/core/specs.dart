import 'package:flutter/material.dart';

import 'app_state.dart';
import 'db.dart';
import 'perms.dart';
import 'store.dart';
import 'util.dart';
import '../widgets.dart';

// ====================================================================== record types
const tUnit = 'unit'; // branch / department: the scope a person is assigned to
const tProject = 'project';
const tTask = 'task';
const tMaterial = 'material';
const tLabour = 'labour';
const tSubbill = 'subbill';
const tClientbill = 'clientbill';
const tSiterec = 'siterec';
const tDrawing = 'drawing';
const tAudit = 'audit';
const tSettings = 'settings';
const entityTypes = {tUnit, tProject, tTask, tMaterial, tLabour, tSubbill, tClientbill, tSiterec, tDrawing, tAudit, tSettings};
/// Types where the newest write simply wins (no conflict dialog).
const lastWriterWinsTypes = {tAudit, tSettings};
/// Types that must reach a new device before the records that refer to them.
const syncFirstTypes = {tUnit, tProject};

// ====================================================================== field model
enum FT { text, multiline, number, money, date, time, choice, ref, multiref, flag, phone, email }

class Fld {
  final String key, label;
  final FT t;
  final List<String> opts;
  final String? ref; // record type this field points to
  final bool req;
  final String? hint;
  final String? def;
  const Fld(this.key, this.label, this.t, {this.opts = const [], this.ref, this.req = false, this.hint, this.def});
}

/// A one-tap workflow button on a record (Approve, Resolve, Check out ...): sets fields and saves.
class RecAction {
  final String label;
  final IconData icon;
  final Set<String>? roles; // null = anyone who may edit the record
  final bool Function(Rec) visible;
  final Map<String, dynamic> Function(Rec) apply;
  final String? confirm;
  const RecAction(this.label, this.icon, this.visible, this.apply, {this.roles, this.confirm});
}

/// Records of another type that point to this one (replies of a ticket, movements of an item ...), shown on the detail screen.
class ChildDef {
  final String type, refKey, label;
  const ChildDef(this.type, this.refKey, this.label);
}

typedef SpecBefore = Future<Map<String, dynamic>?> Function(Map<String, dynamic> data, Rec? existing);
typedef SpecAfter = Future<void> Function(Rec rec);

/// 0 = none, 1 = fine (green), 2 = soon (orange), 3 = overdue / expired (light red).
Color? alertTint(int level) => switch (level) { 3 => const Color(0xFFFFDADA), 2 => const Color(0xFFFFE8CC), 1 => const Color(0xFFDDF3E1), _ => null };
Color alertColor(int level) => switch (level) { 3 => const Color(0xFFE5484D), 2 => const Color(0xFFF08A24), _ => const Color(0xFF2EA66B) };

class Spec {
  final String type, title, plural;
  final IconData icon;
  final Color color;
  final List<Fld> fields;
  final String Function(Rec) titleOf;
  final String Function(Rec) subtitleOf;
  final String? statusKey; // field shown as a coloured chip
  final String? numberPrefix; // e.g. 'TKT' -> TKT-2026-001 in field `no`
  final String? dateKey; // used to sort
  final bool descending;
  final int Function(Rec)? alert; // colour coding of a row (see alertTint)
  final List<RecAction> actions;
  final List<ChildDef> children;
  final SpecBefore? beforeSave;
  final SpecAfter? afterSave;
  final int? alertRecent; // the Alerts screen only lists records of the last N days (history types)
  final String? privType; // (not used by the generated apps)
  final List<Fld> privFields;
  const Spec({
    required this.type, required this.title, required this.plural, required this.icon, required this.color, required this.fields,
    required this.titleOf, required this.subtitleOf, this.statusKey, this.numberPrefix, this.dateKey, this.descending = false,
    this.alert, this.actions = const [], this.children = const [], this.beforeSave, this.afterSave, this.alertRecent, this.privType, this.privFields = const [],
  });

  Fld? field(String k) {
    for (final f in [...fields, ...privFields]) {
      if (f.key == k) return f;
    }
    return null;
  }
}

String _s(Rec r, String k) => r.s(k);

/// 1234567.5 -> "12,34,567.50" (Indian digit grouping).
String money(num v) {
  final neg = v < 0;
  final parts = v.abs().toStringAsFixed(2).split('.');
  var i = parts[0];
  if (i.length > 3) {
    final last3 = i.substring(i.length - 3);
    var rest = i.substring(0, i.length - 3);
    final g = <String>[];
    while (rest.length > 2) {
      g.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) g.insert(0, rest);
    i = '${g.join(',')},$last3';
  }
  return '${neg ? '-' : ''}$i.${parts[1]}';
}

/// Colour of a status chip.
Color statusColor(String s) {
  const green = {'Active', 'Approved', 'Completed', 'Resolved', 'Closed', 'Done', 'Present', 'Received', 'Valid', 'Delivered', 'Paid', 'Available', 'Verified', 'Passed', 'Fixed'};
  const orange = {'Pending', 'Planned', 'Requested', 'Submitted', 'New', 'Open', 'In progress', 'In Progress', 'On hold', 'On Hold', 'Assigned', 'Waiting', 'Late', 'Half day', 'Draft', 'Scheduled', 'Due soon', 'Low stock'};
  const red = {'Rejected', 'Cancelled', 'Inactive', 'Absent', 'Overdue', 'Expired', 'Breached', 'Urgent', 'Failed', 'Out of stock', 'Suspended'};
  if (green.contains(s)) return const Color(0xFF2E9E5B);
  if (orange.contains(s)) return const Color(0xFFE08A00);
  if (red.contains(s)) return const Color(0xFFD64545);
  return const Color(0xFF3F7FEA);
}

double num_(Rec r, String k) => double.tryParse(r.s(k)) ?? 0;
String _joinNonEmpty(Iterable<String> a, [String sep = ' · ']) => a.where((x) => x.trim().isNotEmpty).join(sep);
int daysTo(String? date) {
  final d = parseDate(date);
  return d == null ? 99999 : d.difference(today()).inDays;
}
/// Light red when the date has passed, orange when it is within [soon] days, green otherwise (0 when there is no date).
int dateAlert(String? date, [int soon = 10]) {
  if (date == null || date.isEmpty) return 0;
  final n = daysTo(date);
  return n < 0 ? 3 : (n <= soon ? 2 : 1);
}

// ====================================================================== choices
const projStatuses = ['Planning', 'Active', 'On hold', 'Completed'];
const taskStatuses = ['Not started', 'In progress', 'Delayed', 'Done'];
const matKinds = ['Requisition', 'Received', 'Issued', 'Wastage'];
const trades = ['Mason', 'Carpenter', 'Electrician', 'Plumber', 'Painter', 'Helper', 'Bar bender', 'Other'];
const crewTypes = ['Own crew', 'Subcontractor'];
const payStatuses = ['Due', 'Paid'];
const subStatuses = ['Submitted', 'Approved', 'Paid'];
const billStatuses = ['Raised', 'Part paid', 'Paid'];
const siteKinds = ['Daily report', 'Safety incident', 'Inspection', 'Snag'];
const siteStatuses = ['Open', 'Closed'];
const drawStatuses = ['Submitted', 'Approved', 'Rejected', 'Superseded'];

final specUnit = Spec(
  type: tUnit, title: 'Branch', plural: 'Branches', icon: Icons.apartment_rounded, color: const Color(0xFF8B6CF0),
  fields: const [
    Fld('name', 'Name', FT.text, req: true),
    Fld('code', 'Code', FT.text),
    Fld('address', 'Address / location', FT.multiline),
    Fld('head', 'Head / in-charge', FT.text),
  ],
  titleOf: (r) => _s(r, 'name'), subtitleOf: (r) => _joinNonEmpty([_s(r, 'code'), _s(r, 'head')]),
);

final specProject = Spec(
  type: tProject, title: 'Project', plural: 'Projects', icon: Icons.construction_rounded, color: const Color(0xFFF08A24),
  fields: [
    Fld('name', 'Project name', FT.text, req: true),
    Fld('site', 'Site', FT.text),
    Fld('client', 'Client', FT.text),
    Fld('clientMobile', 'Client mobile (logs in with this)', FT.phone),
    Fld('contractValue', 'Contract value', FT.money, req: true),
    Fld('start', 'Start date', FT.date),
    Fld('end', 'Planned end date', FT.date),
    Fld('budget', 'Budget (cost)', FT.money),
    Fld('actualCost', 'Actual cost so far', FT.money, hint: 'Worked out for you'),
    Fld('billed', 'Billed to client', FT.money, hint: 'Worked out for you'),
    Fld('received', 'Received from client', FT.money, hint: 'Worked out for you'),
    Fld('percent', 'Progress %', FT.number, hint: 'Worked out from the work packages'),
    Fld('status', 'Status', FT.choice, opts: projStatuses, def: 'Planning'),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty([r.s('site'), r.s('percent').isEmpty ? '' : r.s('percent') + '% done', r.s('end').isEmpty ? '' : 'ends ' + fmtDate(r.s('end')), r.s('status')]),
  statusKey: 'status',
  dateKey: 'end',
  alert: (r) => projectAlert(r),
  beforeSave: projectBefore,
  actions: [
      RecAction('Start', Icons.play_arrow_rounded, (r) => r.s('status') == 'Planning', (r) => {'status': 'Active'}, roles: {'org_admin', 'pm'}, ),
      RecAction('Hold', Icons.pause_circle_outline, (r) => r.s('status') == 'Active', (r) => {'status': 'On hold'}, roles: {'org_admin', 'pm'}, ),
      RecAction('Resume', Icons.play_circle_outline, (r) => r.s('status') == 'On hold', (r) => {'status': 'Active'}, roles: {'org_admin', 'pm'}, ),
      RecAction('Complete', Icons.task_alt, (r) => r.s('status') == 'Active', (r) => {'status': 'Completed'}, roles: {'org_admin', 'pm'}, confirm: 'Mark the project complete?', ),
    ],
  children: [ChildDef(tTask, 'projectId', 'Work packages'), ChildDef(tMaterial, 'projectId', 'Materials'), ChildDef(tLabour, 'projectId', 'Labour'), ChildDef(tSubbill, 'projectId', 'Subcontractor bills'), ChildDef(tClientbill, 'projectId', 'Client bills'), ChildDef(tSiterec, 'projectId', 'Site records'), ChildDef(tDrawing, 'projectId', 'Drawings')],
);

final specTask = Spec(
  type: tTask, title: 'Work package', plural: 'Schedule and tasks', icon: Icons.event_note_rounded, color: const Color(0xFF2F6AE0),
  fields: [
    Fld('projectId', 'Project', FT.ref, ref: tProject, req: true),
    Fld('name', 'Work package', FT.text, req: true),
    Fld('plannedStart', 'Planned start', FT.date),
    Fld('plannedEnd', 'Planned end', FT.date, req: true),
    Fld('actualStart', 'Actual start', FT.date),
    Fld('actualEnd', 'Actual end', FT.date),
    Fld('percent', 'Percent complete', FT.number, def: '0'),
    Fld('delayReason', 'Delay reason', FT.text),
    Fld('status', 'Status', FT.choice, opts: taskStatuses, def: 'Not started'),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('projectName'), r.s('name')], ' - '),
  subtitleOf: (r) => _joinNonEmpty([r.s('percent') + '%', 'ends ' + fmtDate(r.s('plannedEnd')), r.s('status')]),
  statusKey: 'status',
  dateKey: 'plannedEnd',
  alert: (r) => taskAlert(r),
  beforeSave: taskBefore,
  afterSave: projectTotalsAfter,
  actions: [
      RecAction('Start', Icons.play_arrow_rounded, (r) => r.s('status') == 'Not started', (r) => {'status': 'In progress', 'actualStart': dateStr(today())}, roles: {'org_admin', 'pm', 'engineer'}, ),
      RecAction('Done', Icons.task_alt, (r) => r.s('status') != 'Done', (r) => {'status': 'Done', 'percent': 100, 'actualEnd': dateStr(today())}, roles: {'org_admin', 'pm', 'engineer'}, confirm: 'Mark this work package 100% done?', ),
    ],
);

final specMaterial = Spec(
  type: tMaterial, title: 'Material entry', plural: 'Materials and site stock', icon: Icons.inventory_2_rounded, color: const Color(0xFF8B6CF0),
  fields: [
    Fld('projectId', 'Project', FT.ref, ref: tProject, req: true),
    Fld('kind', 'Entry', FT.choice, opts: matKinds, def: 'Received'),
    Fld('item', 'Material', FT.text, req: true),
    Fld('qty', 'Quantity', FT.number, req: true),
    Fld('uom', 'Unit (bag, kg, nos ...)', FT.text),
    Fld('rate', 'Rate', FT.money),
    Fld('amount', 'Amount', FT.money, hint: 'Worked out for you'),
    Fld('date', 'Date', FT.date),
    Fld('supplier', 'Supplier / PO no', FT.text),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('kind'), r.s('item')], ' - '),
  subtitleOf: (r) => _joinNonEmpty([r.s('projectName'), r.s('qty') + ' ' + r.s('uom'), money(num_(r, 'amount')), fmtDate(r.s('date'))]),
  dateKey: 'date',
  descending: true,
  alert: (r) => r.s('kind') == 'Wastage' ? 2 : (r.s('kind') == 'Requisition' ? 2 : 1),
  beforeSave: materialBefore,
  afterSave: projectTotalsAfter,
);

final specLabour = Spec(
  type: tLabour, title: 'Labour entry', plural: 'Labour and wages', icon: Icons.engineering_rounded, color: const Color(0xFFF0668F),
  fields: [
    Fld('projectId', 'Project', FT.ref, ref: tProject, req: true),
    Fld('date', 'Date', FT.date, req: true),
    Fld('trade', 'Trade / crew', FT.choice, opts: trades, def: 'Mason'),
    Fld('crewType', 'Crew', FT.choice, opts: crewTypes, def: 'Own crew'),
    Fld('workers', 'Workers present', FT.number, req: true),
    Fld('rate', 'Wage per day', FT.money, req: true),
    Fld('amount', 'Wages', FT.money, hint: 'Worked out for you'),
    Fld('status', 'Status', FT.choice, opts: payStatuses, def: 'Due'),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('projectName'), r.s('trade')], ' - '),
  subtitleOf: (r) => _joinNonEmpty([fmtDate(r.s('date')), r.s('workers') + ' workers', money(num_(r, 'amount')), r.s('status')]),
  statusKey: 'status',
  dateKey: 'date',
  descending: true,
  alert: (r) => r.s('status') == 'Paid' ? 1 : 2,
  beforeSave: labourBefore,
  afterSave: projectTotalsAfter,
  actions: [
      RecAction('Paid', Icons.paid_rounded, (r) => r.s('status') == 'Due', (r) => {'status': 'Paid'}, roles: {'org_admin', 'pm', 'accountant'}, ),
    ],
);

final specSubbill = Spec(
  type: tSubbill, title: 'Subcontractor bill', plural: 'Subcontractors and running bills', icon: Icons.receipt_long_rounded, color: const Color(0xFFE5484D),
  fields: [
    Fld('projectId', 'Project', FT.ref, ref: tProject, req: true),
    Fld('subcontractor', 'Subcontractor', FT.text, req: true),
    Fld('workOrder', 'Work order value', FT.money, req: true),
    Fld('billAmount', 'This running bill', FT.money, req: true),
    Fld('retentionPct', 'Retention %', FT.number, def: '5'),
    Fld('retention', 'Retention held', FT.money, hint: 'Worked out for you'),
    Fld('payable', 'Payable now', FT.money, hint: 'Worked out for you'),
    Fld('date', 'Bill date', FT.date),
    Fld('status', 'Status', FT.choice, opts: subStatuses, def: 'Submitted'),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('no'), r.s('subcontractor')], ' - '),
  subtitleOf: (r) => _joinNonEmpty([r.s('projectName'), money(num_(r, 'billAmount')), 'payable ' + money(num_(r, 'payable')), r.s('status')]),
  statusKey: 'status',
  numberPrefix: 'SUB',
  dateKey: 'date',
  descending: true,
  alert: (r) => r.s('status') == 'Paid' ? 1 : 2,
  beforeSave: subbillBefore,
  afterSave: projectTotalsAfter,
  actions: [
      RecAction('Approve', Icons.thumb_up_alt_outlined, (r) => r.s('status') == 'Submitted', (r) => {'status': 'Approved'}, roles: {'org_admin', 'pm'}, ),
      RecAction('Paid', Icons.paid_rounded, (r) => r.s('status') == 'Approved', (r) => {'status': 'Paid'}, roles: {'org_admin', 'pm', 'accountant'}, ),
    ],
);

final specClientbill = Spec(
  type: tClientbill, title: 'Client bill', plural: 'Client bills and payments', icon: Icons.request_quote_rounded, color: const Color(0xFF2EA66B),
  fields: [
    Fld('projectId', 'Project', FT.ref, ref: tProject, req: true),
    Fld('date', 'Bill date', FT.date),
    Fld('amount', 'Bill amount', FT.money, req: true),
    Fld('retentionPct', 'Retention %', FT.number),
    Fld('retention', 'Retention held', FT.money, hint: 'Worked out for you'),
    Fld('payable', 'Payable by client', FT.money, hint: 'Worked out for you'),
    Fld('received', 'Received', FT.money),
    Fld('receivedOn', 'Received on', FT.date),
    Fld('dueDate', 'Due date', FT.date),
    Fld('status', 'Status', FT.choice, opts: billStatuses, def: 'Raised'),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('no'), r.s('projectName')], ' - '),
  subtitleOf: (r) => _joinNonEmpty([money(num_(r, 'amount')), 'received ' + money(num_(r, 'received')), r.s('status')]),
  statusKey: 'status',
  numberPrefix: 'CBL',
  dateKey: 'dueDate',
  descending: true,
  alert: (r) => r.s('status') == 'Paid' ? 1 : (r.s('dueDate').isEmpty ? 2 : dateAlert(r.s('dueDate'), 7)),
  beforeSave: clientbillBefore,
  afterSave: projectTotalsAfter,
);

final specSiterec = Spec(
  type: tSiterec, title: 'Site record', plural: 'Site records', icon: Icons.assignment_rounded, color: const Color(0xFF2F6AE0),
  fields: [
    Fld('projectId', 'Project', FT.ref, ref: tProject, req: true),
    Fld('kind', 'Record', FT.choice, opts: siteKinds, def: 'Daily report'),
    Fld('date', 'Date', FT.date),
    Fld('title', 'Title', FT.text, req: true),
    Fld('details', 'Details', FT.multiline),
    Fld('link', 'Photos / link', FT.text),
    Fld('status', 'Status', FT.choice, opts: siteStatuses, def: 'Open'),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('kind'), r.s('title')], ' - '),
  subtitleOf: (r) => _joinNonEmpty([r.s('projectName'), fmtDate(r.s('date')), r.s('status')]),
  statusKey: 'status',
  dateKey: 'date',
  descending: true,
  alert: (r) => r.s('status') == 'Closed' ? 1 : (r.s('kind') == 'Safety incident' ? 3 : (r.s('kind') == 'Snag' ? 2 : 1)),
  beforeSave: siterecBefore,
  actions: [
      RecAction('Close', Icons.task_alt, (r) => r.s('status') == 'Open', (r) => {'status': 'Closed'}, roles: {'org_admin', 'pm', 'engineer'}, confirm: 'Close this record (snag fixed / incident resolved)?', ),
    ],
);

final specDrawing = Spec(
  type: tDrawing, title: 'Drawing', plural: 'Drawings and revisions', icon: Icons.architecture_rounded, color: const Color(0xFF8B6CF0),
  fields: [
    Fld('projectId', 'Project', FT.ref, ref: tProject, req: true),
    Fld('title', 'Drawing', FT.text, req: true),
    Fld('revision', 'Revision', FT.text, req: true, def: 'R0'),
    Fld('link', 'Link to the file', FT.text),
    Fld('status', 'Approval status', FT.choice, opts: drawStatuses, def: 'Submitted'),
    Fld('notes', 'Notes', FT.text),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('title'), r.s('revision')], ' '),
  subtitleOf: (r) => _joinNonEmpty([r.s('projectName'), r.s('status')]),
  statusKey: 'status',
  alert: (r) => r.s('status') == 'Submitted' ? 2 : (r.s('status') == 'Approved' ? 1 : 0),
  beforeSave: drawingBefore,
  actions: [
      RecAction('Approve', Icons.thumb_up_alt_outlined, (r) => r.s('status') == 'Submitted', (r) => {'status': 'Approved'}, roles: {'org_admin', 'pm'}, ),
      RecAction('Reject', Icons.thumb_down_alt_outlined, (r) => r.s('status') == 'Submitted', (r) => {'status': 'Rejected'}, roles: {'org_admin', 'pm'}, confirm: 'Reject this drawing?', ),
    ],
);

final Map<String, Spec> specs = {
  tUnit: specUnit,
  tProject: specProject,
  tTask: specTask,
  tMaterial: specMaterial,
  tLabour: specLabour,
  tSubbill: specSubbill,
  tClientbill: specClientbill,
  tSiterec: specSiterec,
  tDrawing: specDrawing,
};

/// Choices a person may pick (approvals can only be given by the right roles; the spreadsheet script refuses them from anyone else).
List<String> domainOptions(Spec spec, Fld f, Map<String, dynamic> v) {
  if (spec.type == tDrawing && f.key == 'status' && !Perms.hasAny({'org_admin', 'pm'})) return [for (final o in f.opts) if (o != 'Approved') o];
  if (spec.type == tDrawing && f.key == 'status' && !Perms.hasAny({'org_admin', 'pm'})) return [for (final o in f.opts) if (o != 'Rejected') o];
  if (spec.type == tSubbill && f.key == 'status' && !Perms.hasAny({'org_admin', 'pm'})) return [for (final o in f.opts) if (o != 'Approved') o];
  if (spec.type == tSubbill && f.key == 'status' && !Perms.hasAny({'org_admin', 'pm', 'accountant'})) return [for (final o in f.opts) if (o != 'Paid') o];
  if (spec.type == tProject && f.key == 'status' && !Perms.hasAny({'org_admin', 'pm'})) return [for (final o in f.opts) if (o != 'Completed') o];
  return f.opts;
}

/// Called when a field changes in a form (dependent choices).
void domainOnChange(Spec spec, String key, Map<String, dynamic> v) {
}


// ====================================================================== construction rules
void _say(String m) {
  final c = navKey.currentContext;
  if (c != null) toast(c, m);
}

double _n(dynamic v) => double.tryParse('${v ?? ''}') ?? 0;
double _r2(double v) => double.parse(v.toStringAsFixed(2));

/// Light red = past the planned end (or cost over budget) and not complete, orange = ends within 14 days.
int projectAlert(Rec r) {
  if (r.s('status') == 'Completed') return 1;
  if (_n(r.s('budget')) > 0 && _n(r.s('actualCost')) > _n(r.s('budget'))) return 3;
  if (r.s('end').isEmpty) return 1;
  final d = daysTo(r.s('end'));
  return d < 0 ? 3 : (d <= 14 ? 2 : 1);
}

int taskAlert(Rec r) {
  if (r.s('status') == 'Done') return 1;
  if (r.s('plannedEnd').isEmpty) return 1;
  final d = daysTo(r.s('plannedEnd'));
  return d < 0 ? 3 : (d <= 7 ? 2 : 1);
}

Future<Map<String, dynamic>?> _projectOf(Map<String, dynamic> data) async {
  final p = await Store.get('${data['projectId'] ?? ''}');
  if (p == null) {
    _say('Choose the project.');
    return null;
  }
  if (p.s('status') == 'Completed') {
    _say('This project is completed.');
    return null;
  }
  data['mobile'] = p.s('mobile');
  if ('${data['unitId'] ?? ''}'.isEmpty) data['unitId'] = p.s('unitId');
  return data;
}

Future<Map<String, dynamic>?> projectBefore(Map<String, dynamic> data, Rec? existing) async {
  data['clientMobile'] = normMobile('${data['clientMobile'] ?? ''}');
  data['mobile'] = data['clientMobile'];
  final a = '${data['start'] ?? ''}', b = '${data['end'] ?? ''}';
  if (a.isNotEmpty && b.isNotEmpty && b.compareTo(a) < 0) {
    _say('The end date is before the start date.');
    return null;
  }
  if (_n(data['contractValue']) <= 0) {
    _say('Enter the contract value.');
    return null;
  }
  if ('${data['status']}' == 'Completed' && existing != null) {
    final open = (await Store.list(tTask)).where((t) => t.s('projectId') == existing.id && t.s('status') != 'Done').length;
    if (open > 0) {
      _say('$open work packages are not done yet.');
      return null;
    }
  }
  return data;
}

Future<void> projectTotalsAfter(Rec r) async {
  final p = await Store.get(r.s('projectId'));
  if (p == null) return;
  var cost = 0.0, billed = 0.0, received = 0.0;
  for (final m in await Store.list(tMaterial)) {
    if (m.s('projectId') == p.id && m.s('kind') == 'Received') cost += num_(m, 'amount');
  }
  for (final l in await Store.list(tLabour)) {
    if (l.s('projectId') == p.id && l.s('crewType') != 'Subcontractor') cost += num_(l, 'amount');
  }
  for (final s in await Store.list(tSubbill)) {
    if (s.s('projectId') == p.id && s.s('status') != 'Submitted') cost += num_(s, 'billAmount');
  }
  for (final c in await Store.list(tClientbill)) {
    if (c.s('projectId') != p.id) continue;
    billed += num_(c, 'amount');
    received += num_(c, 'received');
  }
  var sum = 0.0, count = 0;
  for (final t in await Store.list(tTask)) {
    if (t.s('projectId') != p.id) continue;
    sum += _n(t.s('percent'));
    count++;
  }
  final pct = count == 0 ? 0 : (sum / count).round();
  if (_n(p.s('actualCost')) != cost || _n(p.s('billed')) != billed || _n(p.s('received')) != received || _n(p.s('percent')) != pct) {
    await Store.save(tProject, id: p.id, data: {...p.data, 'actualCost': _r2(cost), 'billed': _r2(billed), 'received': _r2(received), 'percent': pct}, audit: false);
  }
}

Future<Map<String, dynamic>?> taskBefore(Map<String, dynamic> data, Rec? existing) async {
  if (await _projectOf(data) == null) return null;
  var pc = _n(data['percent']);
  if (pc < 0 || pc > 100) {
    _say('Percent complete must be between 0 and 100.');
    return null;
  }
  final ps = '${data['plannedStart'] ?? ''}', pe = '${data['plannedEnd'] ?? ''}';
  if (ps.isNotEmpty && pe.compareTo(ps) < 0) {
    _say('Planned end is before the planned start.');
    return null;
  }
  if ('${data['status']}' == 'Done') {
    data['percent'] = 100;
    if ('${data['actualEnd'] ?? ''}'.isEmpty) data['actualEnd'] = dateStr(today());
  } else if (pc >= 100) {
    _say('Set the status to Done for a 100% work package.');
    return null;
  }
  final late = '${data['status']}' != 'Done' && pe.isNotEmpty && daysTo(pe) < 0;
  if (late && '${data['status']}' != 'Delayed' && '${data['delayReason'] ?? ''}'.isEmpty) data['status'] = 'Delayed';
  if ('${data['status']}' == 'Delayed' && '${data['delayReason'] ?? ''}'.trim().isEmpty) {
    _say('Write the reason for the delay.');
    return null;
  }
  if ('${data['status']}' == 'In progress' && '${data['actualStart'] ?? ''}'.isEmpty) data['actualStart'] = dateStr(today());
  return data;
}

double _stock(Iterable<Rec> all, String projectId, String item, String? skipId) {
  var q = 0.0;
  for (final m in all) {
    if (m.id == skipId || m.s('projectId') != projectId || m.s('item').trim().toLowerCase() != item.trim().toLowerCase()) continue;
    if (m.s('kind') == 'Received') q += _n(m.s('qty'));
    if (m.s('kind') == 'Issued' || m.s('kind') == 'Wastage') q -= _n(m.s('qty'));
  }
  return q;
}

Future<Map<String, dynamic>?> materialBefore(Map<String, dynamic> data, Rec? existing) async {
  if (await _projectOf(data) == null) return null;
  final qty = _n(data['qty']);
  if (qty <= 0) {
    _say('Enter the quantity.');
    return null;
  }
  final kind = '${data['kind']}';
  if (kind == 'Issued' || kind == 'Wastage') {
    final have = _stock(await Store.list(tMaterial), '${data['projectId']}', '${data['item']}', existing?.id);
    if (qty > have + 0.0001) {
      _say('Only ${have.toStringAsFixed(2)} ${data['uom'] ?? ''} of ${data['item']} is in stock at this site.');
      return null;
    }
  }
  data['amount'] = _r2(qty * _n(data['rate']));
  if ('${data['date'] ?? ''}'.isEmpty) data['date'] = dateStr(today());
  return data;
}

Future<Map<String, dynamic>?> labourBefore(Map<String, dynamic> data, Rec? existing) async {
  if (await _projectOf(data) == null) return null;
  if (_n(data['workers']) <= 0 || _n(data['rate']) <= 0) {
    _say('Enter the number of workers and the wage per day.');
    return null;
  }
  data['amount'] = _r2(_n(data['workers']) * _n(data['rate']));
  return data;
}

Future<Map<String, dynamic>?> subbillBefore(Map<String, dynamic> data, Rec? existing) async {
  if (await _projectOf(data) == null) return null;
  final bill = _n(data['billAmount']), wo = _n(data['workOrder']);
  if (bill <= 0 || wo <= 0) {
    _say('Enter the work order value and the bill amount.');
    return null;
  }
  var before = 0.0;
  for (final s in await Store.list(tSubbill)) {
    if (s.id != existing?.id && s.s('projectId') == '${data['projectId']}' && s.s('subcontractor').trim().toLowerCase() == '${data['subcontractor']}'.trim().toLowerCase()) before += _n(s.s('billAmount'));
  }
  if (before + bill > wo + 0.5) {
    _say('Bills so far ${money(before)} + this bill is more than the work order of ${money(wo)}.');
    return null;
  }
  final ret = _r2(bill * _n(data['retentionPct']) / 100);
  data['retention'] = ret;
  data['payable'] = _r2(bill - ret);
  return data;
}

Future<Map<String, dynamic>?> clientbillBefore(Map<String, dynamic> data, Rec? existing) async {
  if (await _projectOf(data) == null) return null;
  final p = await Store.get('${data['projectId']}');
  final amt = _n(data['amount']);
  if (amt <= 0) {
    _say('Enter the bill amount.');
    return null;
  }
  var before = 0.0;
  for (final c in await Store.list(tClientbill)) {
    if (c.id != existing?.id && c.s('projectId') == p!.id) before += num_(c, 'amount');
  }
  if (before + amt > _n(p!.s('contractValue')) + 0.5) {
    _say('Total billed would be more than the contract value of ${money(_n(p.s('contractValue')))}.');
    return null;
  }
  final ret = _r2(amt * _n(data['retentionPct']) / 100);
  data['retention'] = ret;
  data['payable'] = _r2(amt - ret);
  final rec = _n(data['received']);
  if (rec > _n(data['payable']) + 0.5) {
    _say('Received is more than the payable amount.');
    return null;
  }
  data['status'] = rec <= 0 ? 'Raised' : (rec + 0.5 >= _n(data['payable']) ? 'Paid' : 'Part paid');
  if (rec > 0 && '${data['receivedOn'] ?? ''}'.isEmpty) data['receivedOn'] = dateStr(today());
  if ('${data['date'] ?? ''}'.isEmpty) data['date'] = dateStr(today());
  return data;
}

Future<Map<String, dynamic>?> siterecBefore(Map<String, dynamic> data, Rec? existing) async {
  if (await _projectOf(data) == null) return null;
  if ('${data['date'] ?? ''}'.isEmpty) data['date'] = dateStr(today());
  return data;
}

Future<Map<String, dynamic>?> drawingBefore(Map<String, dynamic> data, Rec? existing) async {
  if (await _projectOf(data) == null) return null;
  if (existing == null || '${data['revision']}' != existing.s('revision')) {
    for (final d in await Store.list(tDrawing)) {
      if (d.id != existing?.id && d.s('projectId') == '${data['projectId']}' && d.s('title').toLowerCase() == '${data['title']}'.toLowerCase() && d.s('revision').toLowerCase() == '${data['revision']}'.toLowerCase()) {
        _say('Revision ${data['revision']} of this drawing already exists.');
        return null;
      }
    }
  }
  if ('${data['status']}' == 'Approved') {
    for (final d in await Store.list(tDrawing)) {
      if (d.id != existing?.id && d.s('projectId') == '${data['projectId']}' && d.s('title').toLowerCase() == '${data['title']}'.toLowerCase() && d.s('status') == 'Approved') {
        await Store.save(tDrawing, id: d.id, data: {...d.data, 'status': 'Superseded'}, audit: false);
      }
    }
  }
  return data;
}
