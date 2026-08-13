import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/guard_notification.dart';
import '../../core/repositories/device_repository.dart';
import '../dashboard/dashboard_screen.dart';
import '../history/history_screen.dart';
import '../notifications/notifications_screen.dart';
import '../settings/settings_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.repository});

  final DeviceRepository repository;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  String? _latestNotificationId;

  @override
  void initState() {
    super.initState();
    final notifications = widget.repository.notifications;
    _latestNotificationId = notifications.isEmpty
        ? null
        : notifications.first.id;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.repository,
      builder: (context, _) {
        _showIncomingNotificationIfNeeded(context);
        final unreadCount = widget.repository.notifications
            .where((notification) => !notification.isRead)
            .length;
        return Scaffold(
          body: IndexedStack(
            index: _selectedIndex,
            children: [
              DashboardScreen(repository: widget.repository),
              HistoryScreen(repository: widget.repository),
              NotificationsScreen(repository: widget.repository),
              SettingsScreen(repository: widget.repository),
            ],
          ),
          bottomNavigationBar: DecoratedBox(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppColors.line)),
            ),
            child: NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (index) {
                setState(() => _selectedIndex = index);
              },
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: '홈',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.history_outlined),
                  selectedIcon: Icon(Icons.history_rounded),
                  label: '이력',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: unreadCount > 0,
                    label: Text('$unreadCount'),
                    child: const Icon(Icons.notifications_outlined),
                  ),
                  selectedIcon: Badge(
                    isLabelVisible: unreadCount > 0,
                    label: Text('$unreadCount'),
                    child: const Icon(Icons.notifications_rounded),
                  ),
                  label: '알림',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings_rounded),
                  label: '설정',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showIncomingNotificationIfNeeded(BuildContext context) {
    final notifications = widget.repository.notifications;
    if (notifications.isEmpty) return;
    final notification = notifications.first;
    if (notification.id == _latestNotificationId) return;
    _latestNotificationId = notification.id;
    final shouldPresent = notification.level == AlertLevel.info
        ? widget.repository.statusAlertsEnabled
        : widget.repository.dangerAlertsEnabled;
    if (!shouldPresent) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final color = switch (notification.level) {
        AlertLevel.info => AppColors.green,
        AlertLevel.warning => AppColors.orange,
        AlertLevel.danger => AppColors.red,
      };
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: color,
          behavior: SnackBarBehavior.floating,
          content: Row(
            children: [
              const Icon(
                Icons.notifications_active_rounded,
                color: Colors.white,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  notification.title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          action: SnackBarAction(
            label: '보기',
            textColor: Colors.white,
            onPressed: () {
              if (!mounted) return;
              setState(() => _selectedIndex = 2);
            },
          ),
        ),
      );
    });
  }
}
