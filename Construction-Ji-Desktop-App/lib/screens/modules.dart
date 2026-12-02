import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/perms.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../ui.dart';
import 'forms.dart';
import 'notifications_screen.dart';
import 'reports_screen.dart';
import 'users_screen.dart';
import 'backup_screen.dart';


/// One module of the app (a tile on the phone dashboard, an entry in the Windows sidebar).
class Module {
  final IconData icon;
  final String label;
  final Color color;
  final bool Function() visible;
  final Widget Function() build;
  final bool badge; // pending-approval badge
  const Module(this.icon, this.label, this.color, this.visible, this.build, {this.badge = false});
}

List<Module> allModules() => [
      Module(Icons.construction_rounded, 'Projects', const Color(0xFFF08A24), () => Perms.canRead(tProject), () => EntityListScreen(spec: specProject, prefill: {'status': 'Planning'})),
      Module(Icons.event_note_rounded, 'Schedule and tasks', const Color(0xFF2F6AE0), () => Perms.canRead(tTask), () => EntityListScreen(spec: specTask, prefill: {'status': 'Not started', 'percent': 0})),
      Module(Icons.inventory_2_rounded, 'Materials and stock', const Color(0xFF8B6CF0), () => Perms.canRead(tMaterial), () => EntityListScreen(spec: specMaterial, prefill: {'kind': 'Received', 'date': dateStr(today())})),
      Module(Icons.engineering_rounded, 'Labour and wages', const Color(0xFFF0668F), () => Perms.canRead(tLabour), () => EntityListScreen(spec: specLabour, prefill: {'date': dateStr(today()), 'status': 'Due'})),
      Module(Icons.receipt_long_rounded, 'Subcontractor bills', const Color(0xFFE5484D), () => Perms.canRead(tSubbill), () => EntityListScreen(spec: specSubbill, prefill: {'status': 'Submitted', 'date': dateStr(today())})),
      Module(Icons.request_quote_rounded, 'Client bills', const Color(0xFF2EA66B), () => Perms.canRead(tClientbill), () => EntityListScreen(spec: specClientbill, prefill: {'status': 'Raised', 'date': dateStr(today())})),
      Module(Icons.assignment_rounded, 'Site records', const Color(0xFF2F6AE0), () => Perms.canRead(tSiterec), () => EntityListScreen(spec: specSiterec, prefill: {'date': dateStr(today()), 'status': 'Open'})),
      Module(Icons.architecture_rounded, 'Drawings', const Color(0xFF8B6CF0), () => Perms.canRead(tDrawing), () => EntityListScreen(spec: specDrawing, prefill: {'status': 'Submitted'})),

      Module(Icons.apartment_rounded, 'Branches', const Color(0xFF8B6CF0), () => Perms.canRead(tUnit), () => EntityListScreen(spec: specUnit)),
      Module(Icons.notifications_active_rounded, 'Alerts', accentViolet, () => true, () => const NotificationsScreen()),
      Module(Icons.insights_rounded, 'Reports', accentSky, () => Perms.reports, () => const ReportsScreen()),
      Module(Icons.manage_accounts_rounded, 'Users', accentViolet, () => AppState.instance.isAdmin, () => const UsersScreen()),
      Module(Icons.how_to_reg_rounded, 'Approvals', accentPink, () => AppState.instance.isAdmin, () => const UsersScreen(), badge: true),
      Module(Icons.backup_rounded, 'Backup', accentGreen, () => true, () => const BackupScreen()),
    ];

List<Module> visibleModules() => [for (final m in allModules()) if (m.visible()) m];

/// "+" shortcuts. Only what this person's roles may add.
List<(IconData, String, Color, Widget Function())> quickAddItems() => [
      if (Perms.canWrite(tSiterec)) (Icons.assignment_rounded, 'Daily report', const Color(0xFF2F6AE0), () => EntityEditScreen(spec: specSiterec, prefill: {'kind': 'Daily report', 'date': dateStr(today()), 'status': 'Open'})),
      if (Perms.canWrite(tMaterial)) (Icons.inventory_2_rounded, 'Material in / out', const Color(0xFF8B6CF0), () => EntityEditScreen(spec: specMaterial, prefill: {'kind': 'Received', 'date': dateStr(today())})),
      if (Perms.canWrite(tLabour)) (Icons.engineering_rounded, 'Labour attendance', const Color(0xFFF0668F), () => EntityEditScreen(spec: specLabour, prefill: {'date': dateStr(today()), 'status': 'Due'})),
      if (Perms.canWrite(tClientbill)) (Icons.request_quote_rounded, 'Client bill', const Color(0xFF2EA66B), () => EntityEditScreen(spec: specClientbill, prefill: {'status': 'Raised', 'date': dateStr(today())})),

    ];
