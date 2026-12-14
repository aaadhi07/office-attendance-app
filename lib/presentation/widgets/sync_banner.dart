import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

class SyncStatusBanner extends StatelessWidget {
  const SyncStatusBanner({
    super.key,
    required this.isOnline,
    required this.isSyncing,
    required this.pendingCount,
    required this.rejectedCount,
    required this.onSyncNow,
  });

  final bool isOnline;
  final bool isSyncing;
  final int pendingCount;
  final int rejectedCount;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    if (isOnline && !isSyncing && pendingCount == 0 && rejectedCount == 0) {
      return const SizedBox.shrink();
    }

    final Color bg;
    final Color fg;
    final IconData icon;
    final String text;

    if (!isOnline) {
      bg = AppColors.warningBg;
      fg = AppColors.warning;
      icon = Icons.wifi_off_rounded;
      text = pendingCount > 0
          ? 'Offline mode • $pendingCount pending attendance event(s) saved locally'
          : 'Offline mode • Viewing cached workspace data';
    } else if (isSyncing) {
      bg = AppColors.infoBg;
      fg = AppColors.info;
      icon = Icons.sync_rounded;
      text = 'Synchronizing $pendingCount pending attendance event(s)...';
    } else if (rejectedCount > 0 && pendingCount == 0) {
      bg = AppColors.errorBg;
      fg = AppColors.error;
      icon = Icons.warning_amber_rounded;
      text = '$rejectedCount attendance event(s) rejected by server. Review queue.';
    } else {
      bg = AppColors.warningBg;
      fg = AppColors.warning;
      icon = Icons.cloud_upload_outlined;
      text = '$pendingCount pending event(s) waiting to sync';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          bottom: BorderSide(color: fg.withValues(alpha: 0.25)),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (pendingCount > 0 || isSyncing) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: isOnline && !isSyncing ? onSyncNow : null,
              style: TextButton.styleFrom(
                foregroundColor: fg,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 32),
              ),
              child: Text(isSyncing ? 'Syncing...' : 'Sync Now'),
            ),
          ],
        ],
      ),
    );
  }
}
