import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:construction_ji/core/app_state.dart';
import 'package:construction_ji/core/db.dart';
import 'package:construction_ji/core/report_data.dart';
import 'package:construction_ji/core/store.dart';
import 'package:construction_ji/core/util.dart';
import 'package:construction_ji/screens/dashboard.dart';
import 'package:construction_ji/screens/forms.dart';
import 'package:construction_ji/screens/notifications_screen.dart';
import 'package:construction_ji/screens/reports_screen.dart';
import 'package:construction_ji/ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final ids = <String, String>{};
final samples = <String, Map<String, dynamic>>{
    tProject: {"name": "Green Villa", "site": "Plot 12", "client": "Mr Shah", "clientMobile": "9555555641", "contractValue": 5000000, "start": "2026-10-01", "end": "2030-12-31", "budget": 4200000, "status": "Planning"},
    tTask: {"projectName": "Green Villa", "name": "Foundation", "plannedStart": "2026-10-01", "plannedEnd": "2030-11-30", "percent": 20, "status": "In progress"},
    tMaterial: {"projectName": "Green Villa", "kind": "Received", "item": "Cement", "qty": 100, "uom": "bags", "rate": 400, "amount": 40000, "date": "2026-11-20", "supplier": "ABC Traders"},
    tLabour: {"projectName": "Green Villa", "date": "2026-11-20", "trade": "Mason", "crewType": "Own crew", "workers": 8, "rate": 900, "amount": 7200, "status": "Due"},
    tSubbill: {"no": "SUB-2026-0001", "projectName": "Green Villa", "subcontractor": "Raju Electricals", "workOrder": 500000, "billAmount": 100000, "retentionPct": 5, "retention": 5000, "payable": 95000, "date": "2026-11-20", "status": "Submitted"},
    tClientbill: {"no": "CBL-2026-0001", "projectName": "Green Villa", "date": "2026-11-20", "amount": 500000, "retentionPct": 5, "retention": 25000, "payable": 475000, "received": 0, "dueDate": "2030-12-05", "status": "Raised"},
    tSiterec: {"projectName": "Green Villa", "kind": "Daily report", "date": "2026-11-20", "title": "Slab shuttering", "details": "8 masons on site", "status": "Open"},
    tDrawing: {"projectName": "Green Villa", "title": "Ground floor plan", "revision": "R1", "status": "Submitted"},
};

Future<void> show(WidgetTester t, Widget w, {Size size = const Size(420, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  await t.runAsync(() async {
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), builder: (c, child) => SkyBackground(child: child!), home: KeyedSubtree(key: UniqueKey(), child: w)));
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 100));
    }
  });
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('ji_test');
    await databaseFactory.setDatabasesPath(dir.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => dir.path);
    final a = AppState.instance;
    a.session = {'mobile': '9000000001', 'name': 'Admin One', 'role': 'admin', 'status': 'approved', 'orgId': 'org1', 'local': true};
    a.org = {'id': 'org1', 'name': 'Grace Org', 'code': 'ABCDEFGH'};
    final u = await Store.save(tUnit, data: {'name': 'Main branch'});
    ids[tUnit] = u.id;
    for (final e in samples.entries) {
      final d = {...e.value};
      if (specs[e.key]!.field('unitId') != null) d['unitId'] = u.id;
      ids[e.key] = (await Store.save(e.key, data: d)).id;
    }
  });

  testWidgets('dashboard on a phone and on a wide window', (t) async {
    await show(t, Scaffold(body: DashboardBody(open: (_) {})));
    expect(find.text('At a Glance'), findsOneWidget);
    await show(t, Scaffold(body: DashboardBody(open: (_) {}, showTools: false)), size: const Size(1280, 800));
    expect(find.text('At a Glance'), findsOneWidget);
  });

  testWidgets('every list, detail and form renders', (t) async {
    for (final spec in specs.values) {
      await show(t, EntityListScreen(spec: spec));
      expect(find.byType(RecordRow), findsWidgets, reason: spec.plural);
      await show(t, EntityDetailScreen(id: ids[spec.type]!, spec: spec));
      expect(find.text(spec.title), findsWidgets, reason: spec.title);
      await show(t, EntityEditScreen(spec: spec, id: ids[spec.type]));
      expect(find.byType(TextFormField), findsWidgets, reason: spec.title);
    }
  });

  testWidgets('alerts and reports', (t) async {
    await show(t, const NotificationsScreen());
    await show(t, const ReportsScreen());
    for (final n in reportNames) {
      final r = await t.runAsync(() => buildReport(n, DateRange(DateTime(2000), DateTime(2100))));
      expect(r!.headers, isNotEmpty, reason: n);
    }
  });

  test('construction: stock, work-order limit, client bill limit and totals', () async {
    final p = await Store.save(tProject, data: {'name': 'T', 'contractValue': 1000, 'budget': 800, 'status': 'Active'});
    final rec = await materialBefore({'projectId': p.id, 'kind': 'Received', 'item': 'Cement', 'qty': 10, 'rate': 5}, null);
    expect(rec!['amount'], 50);
    await Store.save(tMaterial, data: rec);
    expect(await materialBefore({'projectId': p.id, 'kind': 'Issued', 'item': 'cement', 'qty': 11}, null), isNull);
    expect(await materialBefore({'projectId': p.id, 'kind': 'Issued', 'item': 'cement', 'qty': 4}, null), isNotNull);
    final s1 = await subbillBefore({'projectId': p.id, 'subcontractor': 'S', 'workOrder': 300, 'billAmount': 200, 'retentionPct': 10, 'status': 'Approved'}, null);
    expect(s1!['payable'], 180);
    await Store.save(tSubbill, data: s1);
    expect(await subbillBefore({'projectId': p.id, 'subcontractor': 's', 'workOrder': 300, 'billAmount': 150, 'status': 'Submitted'}, null), isNull);
    expect(num_((await Store.get(p.id))!, 'actualCost'), 250);
    final c1 = await clientbillBefore({'projectId': p.id, 'amount': 600, 'retentionPct': 5, 'received': 100}, null);
    expect(c1!['status'], 'Part paid');
    await Store.save(tClientbill, data: c1);
    expect(await clientbillBefore({'projectId': p.id, 'amount': 500}, null), isNull);
    expect(num_((await Store.get(p.id))!, 'billed'), 600);
    final t = await taskBefore({'projectId': p.id, 'name': 'W', 'plannedEnd': '2020-01-01', 'percent': 30, 'status': 'In progress'}, null);
    expect(t, isNull);
    final t2 = await taskBefore({'projectId': p.id, 'name': 'W', 'plannedEnd': '2020-01-01', 'percent': 30, 'status': 'Delayed', 'delayReason': 'Rain'}, null);
    await Store.save(tTask, data: t2!);
    expect(num_((await Store.get(p.id))!, 'percent'), 30);
  });
}
