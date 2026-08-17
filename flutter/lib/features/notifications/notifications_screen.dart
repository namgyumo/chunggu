import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/guard_notification.dart';
import '../../core/repositories/device_repository.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key, required this.repository});

  final DeviceRepository repository;

  @override
  Widget build(BuildContext context) {
    final notifications = repository.notifications;
    final unreadCount = notifications.where((item) => !item.isRead).length;

    return SafeArea(
      child: CustomScrollView(
        key: const PageStorageKey('notifications-scroll'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
            sliver: SliverList.list(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '알림',
                            style: Theme.of(context).textTheme.headlineLarge,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            unreadCount > 0
                                ? '확인하지 않은 알림이 $unreadCount개 있어요'
                                : '모든 알림을 확인했어요',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    if (unreadCount > 0)
                      TextButton(
                        onPressed: repository.markAllNotificationsRead,
                        child: const Text('모두 읽음'),
                      ),
                  ],
                ),
                const SizedBox(height: 22),
                if (notifications.isEmpty)
                  const _EmptyNotifications()
                else
                  ...notifications.map(
                    (notification) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _NotificationCard(
                        notification: notification,
                        onTap: () =>
                            _showNotificationDetail(context, notification),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showNotificationDetail(
    BuildContext context,
    GuardNotification notification,
  ) {
    repository.markNotificationRead(notification.id);
    final style = _AlertStyle.from(notification.level);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: style.color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(style.icon, color: style.color),
                ),
                const SizedBox(height: 16),
                Text(
                  notification.title,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(notification.message),
                const SizedBox(height: 20),
                _DetailRow(
                  label: '알림 유형',
                  value: _typeLabel(notification.type),
                ),
                if (notification.measuredTemperature != null)
                  _DetailRow(
                    label: '측정 온도',
                    value:
                        '${notification.measuredTemperature!.toStringAsFixed(0)}°C',
                  ),
                if (notification.temperatureLimit != null)
                  _DetailRow(
                    label: '설정 제한',
                    value:
                        '${notification.temperatureLimit!.toStringAsFixed(0)}°C',
                  ),
                if (notification.actionTaken != null)
                  _DetailRow(
                    label: '안전 조치',
                    value: notification.actionTaken!,
                    valueColor: style.color,
                  ),
                _DetailRow(
                  label: '발생 시각',
                  value: _fullDateTime(notification.createdAt),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('확인'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.notification, required this.onTap});

  final GuardNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = _AlertStyle.from(notification.level);
    return Material(
      color: notification.isRead
          ? Colors.white
          : style.color.withValues(alpha: 0.045),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: notification.isRead
              ? AppColors.line
              : style.color.withValues(alpha: 0.24),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: style.color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(style.icon, color: style.color, size: 21),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            notification.title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        if (!notification.isRead)
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: style.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      notification.message,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 9),
                    Text(
                      _notificationTime(notification.createdAt),
                      style: TextStyle(
                        color: style.color,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.valueColor = AppColors.ink,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: valueColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertStyle {
  const _AlertStyle(this.color, this.icon);

  final Color color;
  final IconData icon;

  factory _AlertStyle.from(AlertLevel level) {
    return switch (level) {
      AlertLevel.info => const _AlertStyle(
        AppColors.green,
        Icons.check_circle_rounded,
      ),
      AlertLevel.warning => const _AlertStyle(
        AppColors.orange,
        Icons.thermostat_rounded,
      ),
      AlertLevel.danger => const _AlertStyle(
        AppColors.red,
        Icons.warning_rounded,
      ),
    };
  }
}

class _EmptyNotifications extends StatelessWidget {
  const _EmptyNotifications();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 60),
      child: Column(
        children: [
          Icon(
            Icons.notifications_none_rounded,
            color: AppColors.muted,
            size: 44,
          ),
          SizedBox(height: 12),
          Text('아직 도착한 알림이 없습니다'),
        ],
      ),
    );
  }
}

String _notificationTime(DateTime date) {
  final difference = DateTime.now().difference(date);
  if (difference.inMinutes < 60) return '${difference.inMinutes}분 전';
  if (difference.inHours < 24) return '${difference.inHours}시간 전';
  return '${difference.inDays}일 전';
}

String _typeLabel(GuardNotificationType type) {
  return switch (type) {
    GuardNotificationType.status => '상태 알림',
    GuardNotificationType.temperatureWarning => '온도 주의',
    GuardNotificationType.automaticShutdown => '자동 차단',
    GuardNotificationType.timerFinished => '타이머 종료',
    GuardNotificationType.emergencyStop => '긴급 정지',
    GuardNotificationType.connection => '연결 상태',
    GuardNotificationType.flameDetected => '화염 감지',
    GuardNotificationType.coDetected => 'CO 감지',
  };
}

String _fullDateTime(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${date.year}.$month.$day $hour:$minute';
}
