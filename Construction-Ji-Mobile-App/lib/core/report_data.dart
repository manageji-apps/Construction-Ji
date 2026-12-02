import 'db.dart';
import 'store.dart';
import 'util.dart';

class ReportTable {
  final String title;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String> notes;
  ReportTable(this.title, this.headers, this.rows, {this.notes = const []});
}

class DateRange {
  final DateTime from, to; // inclusive
  const DateRange(this.from, this.to);
  bool has(String? s) {
    final d = parseDate(s);
    return d != null && !d.isBefore(from) && !d.isAfter(to);
  }

  String get label => '${fmtDate(dateStr(from))} to ${fmtDate(dateStr(to))}';
}

String _n(num v) => v % 1 == 0 ? '${v.toInt()}' : v.toStringAsFixed(1);
String d(Rec x, String k) => x.s(k).isEmpty ? '' : fmtDate(x.s(k));

/// The reports of the requirements document. Every figure is calculated from the recorded data, not typed in.
const reportNames = ['Project summary', 'Schedule and delays', 'Site stock', 'Material wastage', 'Labour wages', 'Subcontractor bills', 'Client billing', 'Safety and snags'];

Future<ReportTable> buildReport(String name, DateRange r) async {
  switch (name) {
    case 'Project summary':
      final rows = [for (final x in await Store.sorted(tProject)) if (r.has(x.s('end'))) [x.s('name'), x.s('contractValue'), x.s('budget'), x.s('actualCost'), x.s('billed'), x.s('received'), x.s('percent'), x.s('status')]];
      return ReportTable(name, ['Project', 'Contract', 'Budget', 'Actual cost', 'Billed', 'Received', 'Progress %', 'Status'], rows, notes: []);
    case 'Schedule and delays':
      final rows = [for (final x in await Store.sorted(tTask)) if (r.has(x.s('plannedEnd'))) [x.s('projectName'), x.s('name'), d(x, 'plannedEnd'), d(x, 'actualEnd'), x.s('percent'), x.s('delayReason'), x.s('status')]];
      return ReportTable(name, ['Project', 'Work package', 'Planned end', 'Actual end', '%', 'Delay reason', 'Status'], rows, notes: []);
    case 'Site stock':
      final stock = <String, double>{};
      final label = <String, String>{};
      for (final m in await Store.list(tMaterial)) {
        final k = '${m.s('projectId')}|${m.s('item').trim().toLowerCase()}';
        label[k] = '${m.s('projectName')}|${m.s('item')}|${m.s('uom')}';
        if (m.s('kind') == 'Received') stock[k] = (stock[k] ?? 0) + num_(m, 'qty');
        if (m.s('kind') == 'Issued' || m.s('kind') == 'Wastage') stock[k] = (stock[k] ?? 0) - num_(m, 'qty');
      }
      final rows = [for (final k in stock.keys) [...label[k]!.split('|'), stock[k]!.toStringAsFixed(2)]];
      rows.sort((a, b) => (a[0] + a[1]).compareTo(b[0] + b[1]));
      return ReportTable(name, ['Project', 'Material', 'Unit', 'In stock'], rows, notes: [r.label]);
    case 'Material wastage':
      final rows = [for (final x in await Store.sorted(tMaterial)) if (r.has(x.s('date')) && (x.s('kind') == 'Wastage')) [d(x, 'date'), x.s('projectName'), x.s('item'), x.s('qty'), x.s('amount')]];
      return ReportTable(name, ['Date', 'Project', 'Material', 'Qty', 'Amount'], rows, notes: []);
    case 'Labour wages':
      final rows = [for (final x in await Store.sorted(tLabour)) if (r.has(x.s('date'))) [d(x, 'date'), x.s('projectName'), x.s('trade'), x.s('crewType'), x.s('workers'), x.s('amount'), x.s('status')]];
      return ReportTable(name, ['Date', 'Project', 'Trade', 'Crew', 'Workers', 'Wages', 'Status'], rows, notes: []);
    case 'Subcontractor bills':
      final rows = [for (final x in await Store.sorted(tSubbill)) if (r.has(x.s('date'))) [x.s('no'), x.s('projectName'), x.s('subcontractor'), x.s('workOrder'), x.s('billAmount'), x.s('retention'), x.s('payable'), x.s('status')]];
      return ReportTable(name, ['Bill', 'Project', 'Subcontractor', 'Work order', 'Bill', 'Retention', 'Payable', 'Status'], rows, notes: []);
    case 'Client billing':
      final rows = [for (final x in await Store.sorted(tClientbill)) if (r.has(x.s('date'))) [x.s('no'), x.s('projectName'), x.s('amount'), x.s('retention'), x.s('payable'), x.s('received'), x.s('status')]];
      return ReportTable(name, ['Bill', 'Project', 'Amount', 'Retention', 'Payable', 'Received', 'Status'], rows, notes: []);
    case 'Safety and snags':
      final rows = [for (final x in await Store.sorted(tSiterec)) if (r.has(x.s('date')) && (x.s('kind') == 'Safety incident' || x.s('kind') == 'Snag')) [d(x, 'date'), x.s('projectName'), x.s('kind'), x.s('title'), x.s('status')]];
      return ReportTable(name, ['Date', 'Project', 'Type', 'Title', 'Status'], rows, notes: []);
  }
  return ReportTable(name, ['Report'], const [], notes: ['Unknown report']);
}
