import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/reviewer_controller.dart';
import '../../application/workspace_controller.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/sync_banner.dart';
import 'attendance_screen.dart';
import 'dashboard_screen.dart';
import 'leave_screen.dart';
import 'reviewer_tools_sheet.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workspaceControllerProvider);
    final reviewer = ref.watch(reviewerControllerProvider);
    final controller = ref.read(workspaceControllerProvider.notifier);

    ref.listen<WorkspaceState>(workspaceControllerProvider, (prev, next) {
      final fb = next.feedback;
      if (fb != null && fb.timestampMs != prev?.feedback?.timestampMs) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(fb.message),
              backgroundColor: fb.isError ? AppColors.error : AppColors.primary,
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    });

    final pages = [
      DashboardScreen(
        onViewAllAttendance: () => setState(() => _selectedIndex = 1),
        onOpenLeaveTab: () => setState(() => _selectedIndex = 2),
      ),
      const AttendanceScreen(),
      const LeaveScreen(),
    ];

    final isWide = MediaQuery.sizeOf(context).width >= 720;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.work_history_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'REBS HRMS',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
          ],
        ),
        actions: [
          if (state.pendingCount > 0)
            IconButton(
              tooltip: 'Sync Now',
              onPressed: state.isSyncing ? null : () => controller.syncNow(),
              icon: Badge.count(
                count: state.pendingCount,
                child: const Icon(Icons.sync_rounded),
              ),
            ),
          IconButton(
            tooltip: 'Reviewer & Simulation Tools',
            onPressed: () => showReviewerToolsSheet(context),
            icon: Icon(
              Icons.tune_rounded,
              color: reviewer.simulateOffline ||
                      reviewer.mockScenario.apiValue != 'normal'
                  ? AppColors.warning
                  : null,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Row(
          children: [
            if (isWide)
              NavigationRail(
                selectedIndex: _selectedIndex,
                onDestinationSelected: (idx) =>
                    setState(() => _selectedIndex = idx),
                labelType: NavigationRailLabelType.all,
                destinations: [
                  const NavigationRailDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard_rounded),
                    label: Text('Dashboard'),
                  ),
                  NavigationRailDestination(
                    icon: Badge.count(
                      count: state.pendingCount,
                      isLabelVisible: state.pendingCount > 0,
                      child: const Icon(Icons.fact_check_outlined),
                    ),
                    selectedIcon: const Icon(Icons.fact_check_rounded),
                    label: const Text('Attendance'),
                  ),
                  const NavigationRailDestination(
                    icon: Icon(Icons.event_note_outlined),
                    selectedIcon: Icon(Icons.event_note_rounded),
                    label: Text('Leave'),
                  ),
                ],
              ),
            Expanded(
              child: Column(
                children: [
                  SyncStatusBanner(
                    isOnline: state.isOnline,
                    isSyncing: state.isSyncing,
                    pendingCount: state.pendingCount,
                    rejectedCount: state.rejectedCount,
                    onSyncNow: () => controller.syncNow(),
                  ),
                  if (state.isRefreshing) const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: IndexedStack(
                      index: _selectedIndex,
                      children: pages,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (idx) =>
                  setState(() => _selectedIndex = idx),
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard_rounded),
                  label: 'Dashboard',
                ),
                NavigationDestination(
                  icon: Badge.count(
                    count: state.pendingCount,
                    isLabelVisible: state.pendingCount > 0,
                    child: const Icon(Icons.fact_check_outlined),
                  ),
                  selectedIcon: const Icon(Icons.fact_check_rounded),
                  label: 'Attendance',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.event_note_outlined),
                  selectedIcon: Icon(Icons.event_note_rounded),
                  label: 'Leave',
                ),
              ],
            ),
    );
  }
}
