import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../core/repositories/device_repository.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.repository});

  final DeviceRepository repository;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: repository,
      builder: (context, _) => SafeArea(
        child: ListView(
          key: const PageStorageKey('settings-scroll'),
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
          children: [
            Text('설정', style: Theme.of(context).textTheme.headlineLarge),
            const SizedBox(height: 5),
            Text(
              '기기와 알림 환경을 관리하세요',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: 22),
            const _SectionLabel('연결된 기기'),
            const SizedBox(height: 9),
            _DeviceCard(onPairingTap: () => _showPairingInfo(context)),
            const SizedBox(height: 24),
            const _SectionLabel('알림'),
            const SizedBox(height: 9),
            _SettingsGroup(
              children: [
                _ToggleSettingTile(
                  icon: Icons.warning_amber_rounded,
                  iconColor: AppColors.red,
                  title: '위험 알림',
                  subtitle: '화염, CO, 과열 감지 알림',
                  value: repository.dangerAlertsEnabled,
                  onChanged: (value) => _changeDangerAlerts(context, value),
                ),
                const Divider(height: 1, indent: 66),
                _ToggleSettingTile(
                  icon: Icons.info_outline_rounded,
                  iconColor: AppColors.green,
                  title: '상태 알림',
                  subtitle: '조리 종료와 기기 연결 상태',
                  value: repository.statusAlertsEnabled,
                  onChanged: repository.setStatusAlertsEnabled,
                ),
              ],
            ),
            const SizedBox(height: 24),
            const _SectionLabel('앱 정보'),
            const SizedBox(height: 9),
            const _SettingsGroup(
              children: [
                _InfoSettingTile(
                  icon: Icons.shield_outlined,
                  title: '안전 가이드',
                  trailing: Icons.chevron_right_rounded,
                ),
                Divider(height: 1, indent: 66),
                _InfoSettingTile(
                  icon: Icons.description_outlined,
                  title: '서비스 정보',
                  trailing: Icons.chevron_right_rounded,
                ),
                Divider(height: 1, indent: 66),
                _InfoSettingTile(
                  icon: Icons.info_outline_rounded,
                  title: '앱 버전',
                  value: '1.0.0',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _changeDangerAlerts(BuildContext context, bool enabled) async {
    if (enabled) {
      repository.setDangerAlertsEnabled(true);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: AppColors.red),
        title: const Text('위험 알림을 끌까요?'),
        content: const Text(
          '과열·화염·CO·자동 차단 알림이 화면에 표시되지 않습니다. 알림 이력은 계속 저장됩니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('유지'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            child: const Text('끄기'),
          ),
        ],
      ),
    );
    if (confirmed == true) repository.setDangerAlertsEnabled(false);
  }

  void _showPairingInfo(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.qr_code_scanner_rounded,
                size: 48,
                color: AppColors.navy,
              ),
              const SizedBox(height: 14),
              Text(
                'QR 기기 등록',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 10),
              const Text(
                'Firebase 인증과 기기 QR 발급이 준비되면 이 화면에서 새 기기를 연결할 수 있습니다.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: const Text('확인'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: AppColors.muted,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.onPairingTap});

  final VoidCallback onPairingTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.navy.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(Icons.kitchen_rounded, color: AppColors.navy),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '우리 집 인덕션',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    const Text(
                      'KG-DEMO-001 · 연결됨',
                      style: TextStyle(color: AppColors.green, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.green,
                size: 20,
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onPairingTap,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('새 기기 등록'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.navy,
                side: const BorderSide(color: AppColors.line),
                minimumSize: const Size(0, 46),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _ToggleSettingTile extends StatelessWidget {
  const _ToggleSettingTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      trailing: Switch(value: value, onChanged: onChanged),
    );
  }
}

class _InfoSettingTile extends StatelessWidget {
  const _InfoSettingTile({
    required this.icon,
    required this.title,
    this.trailing,
    this.value,
  });

  final IconData icon;
  final String title;
  final IconData? trailing;
  final String? value;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 3),
      leading: Icon(icon, color: AppColors.muted, size: 22),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      trailing: value != null
          ? Text(value!, style: Theme.of(context).textTheme.bodySmall)
          : Icon(trailing, color: AppColors.muted),
    );
  }
}
