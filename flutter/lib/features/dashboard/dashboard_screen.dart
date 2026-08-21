import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/cooking_session.dart';
import '../../core/models/device_snapshot.dart';
import '../../core/models/safety_policy.dart';
import '../../core/repositories/device_repository.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.repository});

  final DeviceRepository repository;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late double _draftHeatLevel;

  @override
  void initState() {
    super.initState();
    _draftHeatLevel = math
        .max(widget.repository.snapshot.heatLevel, 1)
        .toDouble();
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.repository.snapshot.commandState != CommandState.pending) {
      _draftHeatLevel = math
          .max(widget.repository.snapshot.heatLevel, 1)
          .toDouble();
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.repository.snapshot;
    final isOnline = snapshot.connection == DeviceConnection.online;

    return SafeArea(
      child: CustomScrollView(
        key: const PageStorageKey('dashboard-scroll'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
            sliver: SliverList.list(
              children: [
                _DashboardHeader(snapshot: snapshot),
                const SizedBox(height: 22),
                _SafetyHero(snapshot: snapshot),
                const SizedBox(height: 14),
                _TemperatureChartCard(snapshot: snapshot),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _SensorCard(
                        icon: Icons.local_fire_department_rounded,
                        iconColor: snapshot.flameDetected
                            ? AppColors.red
                            : AppColors.green,
                        label: '화염 감지',
                        value: snapshot.flameDetected ? '감지됨' : '정상',
                        helper: snapshot.flameDetected
                            ? '즉시 확인 필요'
                            : '감지 신호 없음',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _SensorCard(
                        icon: Icons.air_rounded,
                        iconColor: snapshot.coPpm >= 30
                            ? AppColors.red
                            : AppColors.green,
                        label: '일산화탄소',
                        value: '${snapshot.coPpm} ppm',
                        helper: snapshot.coPpm >= 30 ? '환기 필요' : '안전 범위',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _CookingTimelineCard(
                  snapshot: snapshot,
                  latestSession: widget.repository.sessions.isEmpty
                      ? null
                      : widget.repository.sessions.first,
                ),
                const SizedBox(height: 14),
                _SafetyAutomationCard(
                  snapshot: snapshot,
                  onEditLimit: () => _showTemperatureLimitSheet(context),
                  onProtectionChanged: (enabled) =>
                      _changeTemperatureProtection(context, enabled),
                ),
                const SizedBox(height: 14),
                _CookingTimerCard(
                  snapshot: snapshot,
                  onSet: () => _showTimerSheet(context),
                  onCancel: widget.repository.cancelCookingTimer,
                ),
                const SizedBox(height: 14),
                _buildPowerCard(context, snapshot, isOnline),
                const SizedBox(height: 14),
                _buildCookingControlCard(context, snapshot, isOnline),
                if (snapshot.commandState != CommandState.idle) ...[
                  const SizedBox(height: 10),
                  _CommandFeedback(snapshot: snapshot),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('emergency-stop-button'),
                    onPressed: isOnline && snapshot.isPoweredOn
                        ? () => _confirmEmergencyStop(context)
                        : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.red,
                      disabledBackgroundColor: AppColors.line,
                    ),
                    icon: const Icon(Icons.power_settings_new_rounded),
                    label: const Text('긴급 전원 차단'),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '위험 상황에서만 사용하세요. 명령 적용 결과를 확인한 뒤 안전하게 기기를 점검해 주세요.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPowerCard(
    BuildContext context,
    DeviceSnapshot snapshot,
    bool isOnline,
  ) {
    final commandPending = snapshot.commandState == CommandState.pending;
    final canControl = isOnline && !commandPending;

    return _SurfaceCard(
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: (snapshot.isPoweredOn ? AppColors.green : AppColors.muted)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.power_settings_new_rounded,
              color: snapshot.isPoweredOn ? AppColors.green : AppColors.muted,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('인덕션 전원', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 3),
                Text(
                  snapshot.isPoweredOn
                      ? snapshot.isCooking
                            ? '전원 켜짐 · 현재 조리 중'
                            : '전원 켜짐 · 대기 중'
                      : '기기 전원이 꺼져 있습니다',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Switch(
            key: const Key('power-switch'),
            value: snapshot.isPoweredOn,
            activeTrackColor: AppColors.green,
            onChanged: canControl
                ? (enabled) => _changePower(context, enabled, snapshot)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildCookingControlCard(
    BuildContext context,
    DeviceSnapshot snapshot,
    bool isOnline,
  ) {
    final commandPending = snapshot.commandState == CommandState.pending;
    final canControl = isOnline && !commandPending;
    final canAdjustHeat = canControl && snapshot.isCooking;

    return _SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '조리 제어',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      snapshot.isCooking
                          ? '현재 가열 중입니다'
                          : snapshot.isPoweredOn
                          ? '전원은 켜져 있고 조리는 멈춰 있습니다'
                          : '전원을 켜야 조리를 시작할 수 있습니다',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (snapshot.isCooking)
                OutlinedButton.icon(
                  key: const Key('finish-cooking-button'),
                  onPressed: canControl
                      ? widget.repository.finishCooking
                      : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.red,
                    side: const BorderSide(color: AppColors.red),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: const Text('조리 종료'),
                )
              else
                FilledButton.icon(
                  key: const Key('start-cooking-button'),
                  onPressed: canControl && snapshot.isPoweredOn
                      ? widget.repository.startCooking
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('조리 시작'),
                ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('화력', style: TextStyle(fontWeight: FontWeight.w700)),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: snapshot.isCooking
                      ? AppColors.orange.withValues(alpha: 0.12)
                      : AppColors.line,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  snapshot.isCooking ? '${_draftHeatLevel.round()}단' : '대기',
                  style: TextStyle(
                    color: snapshot.isCooking
                        ? AppColors.orange
                        : AppColors.muted,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          Slider(
            key: const Key('heat-slider'),
            value: _draftHeatLevel,
            min: 1,
            max: 9,
            divisions: 8,
            activeColor: AppColors.orange,
            inactiveColor: AppColors.line,
            label: '${_draftHeatLevel.round()}단',
            onChanged: canAdjustHeat
                ? (value) => setState(() => _draftHeatLevel = value)
                : null,
            onChangeEnd: canAdjustHeat
                ? (value) => widget.repository.setHeatLevel(value.round())
                : null,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '약',
                  style: TextStyle(color: AppColors.muted, fontSize: 11),
                ),
                Text(
                  '강',
                  style: TextStyle(color: AppColors.muted, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _changePower(
    BuildContext context,
    bool enabled,
    DeviceSnapshot snapshot,
  ) async {
    if (!enabled && snapshot.isCooking) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(
            Icons.power_settings_new_rounded,
            color: AppColors.red,
          ),
          title: const Text('인덕션 전원을 끌까요?'),
          content: const Text('기기 전원을 끄면 현재 조리도 즉시 종료됩니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              key: const Key('confirm-power-off-button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              child: const Text('전원 끄기'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await widget.repository.setPower(enabled);
  }

  Future<void> _showTemperatureLimitSheet(BuildContext context) async {
    var draftLimit =
        widget.repository.snapshot.safetyPolicy.temperatureLimitCelsius;
    final selectedLimit = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final snapshot = widget.repository.snapshot;
            final willStopNow =
                snapshot.isCooking &&
                snapshot.safetyPolicy.temperatureProtectionEnabled &&
                draftLimit <= snapshot.currentTemperature;
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  24,
                  4,
                  24,
                  24 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '제한 온도 설정',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '측정 온도가 설정값 이상이 되면 가열을 멈추고 조리를 자동으로 종료합니다.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                    const SizedBox(height: 24),
                    Center(
                      child: Text(
                        '${draftLimit.toStringAsFixed(0)}°C',
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontSize: 38,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Slider(
                      key: const Key('temperature-limit-slider'),
                      value: draftLimit,
                      min: SafetyPolicy.minTemperatureLimitCelsius,
                      max: SafetyPolicy.maxTemperatureLimitCelsius,
                      divisions: 40,
                      label: '${draftLimit.toStringAsFixed(0)}°C',
                      activeColor: AppColors.orange,
                      onChanged: (value) {
                        setSheetState(() => draftLimit = value);
                      },
                    ),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('50°C', style: TextStyle(color: AppColors.muted)),
                        Text('250°C', style: TextStyle(color: AppColors.muted)),
                      ],
                    ),
                    if (willStopNow) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: AppColors.red.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: AppColors.red,
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                '현재 온도보다 낮습니다. 적용하면 즉시 조리가 종료됩니다.',
                                style: TextStyle(
                                  color: AppColors.red,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('apply-temperature-limit'),
                        onPressed: () =>
                            Navigator.of(sheetContext).pop(draftLimit),
                        child: const Text('기기에 적용'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (selectedLimit == null || !mounted) return;
    await widget.repository.setTemperatureLimit(selectedLimit);
  }

  Future<void> _changeTemperatureProtection(
    BuildContext context,
    bool enabled,
  ) async {
    if (!enabled) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.shield_outlined, color: AppColors.orange),
          title: const Text('온도 자동 차단을 끌까요?'),
          content: const Text('설정 온도를 넘어도 조리가 자동으로 종료되지 않습니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('유지'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
              child: const Text('끄기'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await widget.repository.setTemperatureProtectionEnabled(enabled);
  }

  Future<void> _showTimerSheet(BuildContext context) async {
    final snapshot = widget.repository.snapshot;
    final maxMinutes = math.max(
      1,
      snapshot.safetyPolicy.maxCookingDuration.inMinutes,
    );
    final remaining = snapshot.isTimerActive
        ? (snapshot.remainingTimer.inSeconds / 60).ceil()
        : math.min(30, maxMinutes);
    var draftMinutes = remaining.clamp(1, maxMinutes).toInt();
    final selectedDuration = await showModalBottomSheet<Duration>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  24,
                  4,
                  24,
                  28 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      snapshot.isTimerActive ? '타이머 시간 변경' : '조리 타이머',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '다이얼을 돌려 원하는 시간을 1분 단위로 설정하세요. 시간이 끝나면 조리만 종료되고 전원은 유지됩니다.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: _CookingTimerDial(
                        key: const Key('cooking-timer-dial'),
                        minutes: draftMinutes,
                        maxMinutes: maxMinutes,
                        onChanged: (value) {
                          setSheetState(() => draftMinutes = value);
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton.outlined(
                          key: const Key('timer-minute-minus'),
                          tooltip: '1분 줄이기',
                          onPressed: draftMinutes > 1
                              ? () => setSheetState(() => draftMinutes--)
                              : null,
                          icon: const Icon(Icons.remove_rounded),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 18),
                          child: Text(
                            '1분 단위로 조절',
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton.outlined(
                          key: const Key('timer-minute-plus'),
                          tooltip: '1분 늘리기',
                          onPressed: draftMinutes < maxMinutes
                              ? () => setSheetState(() => draftMinutes++)
                              : null,
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('apply-cooking-timer'),
                        onPressed: () => Navigator.of(
                          sheetContext,
                        ).pop(Duration(minutes: draftMinutes)),
                        child: Text(
                          snapshot.isTimerActive ? '시간 변경' : '타이머 시작',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (selectedDuration == null || !mounted) return;
    await widget.repository.startCookingTimer(selectedDuration);
  }

  Future<void> _confirmEmergencyStop(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.red,
            size: 36,
          ),
          title: const Text('인덕션을 긴급 정지할까요?'),
          content: const Text('현재 조리가 즉시 중단됩니다. 위험 상황인지 다시 확인해 주세요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              child: const Text('긴급 정지'),
            ),
          ],
        );
      },
    );
    if (confirmed == true && mounted) {
      await widget.repository.emergencyStop();
    }
  }
}

class _DashboardHeader extends StatelessWidget {
  const _DashboardHeader({required this.snapshot});

  final DeviceSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final isOnline = snapshot.connection == DeviceConnection.online;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 245,
                height: 82,
                child: Image.asset(
                  'assets/branding/hestia_banner.png',
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.contain,
                  semanticLabel: '헤스티아 · 우리 집을 안전하게 지키는 인덕션 관리 앱',
                ),
              ),
              const SizedBox(height: 5),
              Text(
                snapshot.name,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: (isOnline ? AppColors.green : AppColors.red).withValues(
              alpha: 0.1,
            ),
            borderRadius: BorderRadius.circular(30),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: isOnline ? AppColors.green : AppColors.red,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                isOnline ? '연결됨' : '오프라인',
                style: TextStyle(
                  color: isOnline ? AppColors.green : AppColors.red,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SafetyHero extends StatelessWidget {
  const _SafetyHero({required this.snapshot});

  final DeviceSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final safe = snapshot.isSafe;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: safe ? AppColors.green : AppColors.red,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.15),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Icon(
                      safe ? Icons.shield_rounded : Icons.warning_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      safe ? '현재 안전해요' : '위험을 확인하세요',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Icon(
                snapshot.isCooking
                    ? Icons.local_fire_department_rounded
                    : Icons.power_settings_new_rounded,
                color: snapshot.isCooking ? AppColors.orange : Colors.white60,
                size: 28,
              ),
            ],
          ),
          const SizedBox(height: 28),
          const Text(
            '현재 냄비 온도',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                snapshot.currentTemperature.toStringAsFixed(0),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 52,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -2,
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 5, bottom: 5),
                child: Text(
                  '°C',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  _timeAgo(snapshot.lastUpdated),
                  style: const TextStyle(color: Colors.white60, fontSize: 11),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CookingTimelineCard extends StatelessWidget {
  const _CookingTimelineCard({
    required this.snapshot,
    required this.latestSession,
  });

  final DeviceSnapshot snapshot;
  final CookingSession? latestSession;

  @override
  Widget build(BuildContext context) {
    final isCooking = snapshot.isCooking;
    final startedAt = isCooking
        ? snapshot.cookingStartedAt
        : latestSession?.startedAt;
    final endedAt = isCooking ? null : latestSession?.endedAt;
    final hasRecord = startedAt != null;
    final detail = isCooking && startedAt != null
        ? '${_elapsedLabel(DateTime.now().difference(startedAt))} 동안 조리 중'
        : latestSession != null
        ? '${latestSession!.durationMinutes}분 조리 · ${latestSession!.wasStoppedSafely ? '정상 종료' : '안전 차단'}'
        : '아직 조리 기록이 없습니다';

    return _SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: (isCooking ? AppColors.orange : AppColors.navy)
                      .withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.schedule_rounded,
                  color: isCooking ? AppColors.orange : AppColors.navy,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isCooking ? '현재 조리 시간' : '최근 조리 시간',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(detail, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: (isCooking ? AppColors.orange : AppColors.green)
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  isCooking
                      ? '진행 중'
                      : hasRecord
                      ? '완료'
                      : '대기',
                  style: TextStyle(
                    color: isCooking ? AppColors.orange : AppColors.green,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _CookingTimePoint(
                  key: const Key('cooking-start-time'),
                  icon: Icons.play_circle_outline_rounded,
                  label: '조리 시작',
                  value: startedAt == null ? '--' : _dateTimeLabel(startedAt),
                  color: AppColors.orange,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.muted,
                  size: 20,
                ),
              ),
              Expanded(
                child: _CookingTimePoint(
                  key: const Key('cooking-end-time'),
                  icon: Icons.stop_circle_outlined,
                  label: '조리 종료',
                  value: isCooking
                      ? '진행 중'
                      : endedAt == null
                      ? '--'
                      : _dateTimeLabel(endedAt),
                  color: isCooking ? AppColors.orange : AppColors.green,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CookingTimePoint extends StatelessWidget {
  const _CookingTimePoint({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 17),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.ink,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorCard extends StatelessWidget {
  const _SensorCard({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.helper,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String helper;

  @override
  Widget build(BuildContext context) {
    return _SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(height: 16),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.ink,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            helper,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.muted, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _SafetyAutomationCard extends StatelessWidget {
  const _SafetyAutomationCard({
    required this.snapshot,
    required this.onEditLimit,
    required this.onProtectionChanged,
  });

  final DeviceSnapshot snapshot;
  final VoidCallback onEditLimit;
  final ValueChanged<bool> onProtectionChanged;

  @override
  Widget build(BuildContext context) {
    final policy = snapshot.safetyPolicy;
    final enabled = policy.temperatureProtectionEnabled;
    final online = snapshot.connection == DeviceConnection.online;
    final pending = snapshot.commandState == CommandState.pending;
    final ratio =
        (snapshot.currentTemperature /
                math.max(policy.temperatureLimitCelsius, 1))
            .clamp(0.0, 1.0)
            .toDouble();
    final remaining =
        policy.temperatureLimitCelsius - snapshot.currentTemperature;

    return _SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: (enabled ? AppColors.green : AppColors.muted)
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  enabled ? Icons.shield_rounded : Icons.shield_outlined,
                  color: enabled ? AppColors.green : AppColors.muted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '온도 자동 차단',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      enabled ? '제한 온도에서 조리를 자동 종료합니다' : '자동 종료가 꺼져 있습니다',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Switch(
                key: const Key('temperature-protection-switch'),
                value: enabled,
                onChanged: online && !pending ? onProtectionChanged : null,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '설정 제한 온도',
                      style: TextStyle(color: AppColors.muted, fontSize: 11),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${policy.temperatureLimitCelsius.toStringAsFixed(0)}°C',
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                key: const Key('temperature-limit-button'),
                onPressed: online && !pending ? onEditLimit : null,
                child: const Text('변경'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 8,
              color: remaining <= policy.warningMarginCelsius
                  ? AppColors.red
                  : AppColors.orange,
              backgroundColor: AppColors.line,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            !enabled
                ? '보호 기능을 켜면 제한 온도가 적용됩니다'
                : remaining > 0
                ? '제한 온도까지 ${remaining.toStringAsFixed(0)}°C 남았습니다'
                : '제한 온도에 도달했습니다',
            style: TextStyle(
              color: remaining <= 0 ? AppColors.red : AppColors.muted,
              fontSize: 11,
              fontWeight: remaining <= 0 ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.red.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.red.withValues(alpha: 0.16)),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.gpp_good_rounded, color: AppColors.red, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '복합 화재 강제 차단 · 항상 켜짐',
                        style: TextStyle(
                          color: AppColors.ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        '250°C 이상 + CO 500ppm 이상 + 화염이 동시에 감지되면 전원을 즉시 차단합니다.',
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: 11,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CookingTimerDial extends StatelessWidget {
  const _CookingTimerDial({
    super.key,
    required this.minutes,
    required this.maxMinutes,
    required this.onChanged,
  });

  final int minutes;
  final int maxMinutes;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 236,
      child: LayoutBuilder(
        builder: (context, constraints) {
          void update(Offset position) {
            final center = Offset(
              constraints.maxWidth / 2,
              constraints.maxHeight / 2,
            );
            var angle =
                math.atan2(position.dy - center.dy, position.dx - center.dx) +
                (math.pi / 2);
            if (angle < 0) angle += math.pi * 2;
            final next = math.max(
              1,
              (angle / (math.pi * 2) * maxMinutes).round(),
            );
            onChanged(next.clamp(1, maxMinutes).toInt());
          }

          return Semantics(
            label: '조리 타이머',
            value: _dialDurationLabel(minutes),
            increasedValue: minutes < maxMinutes
                ? _dialDurationLabel(minutes + 1)
                : null,
            decreasedValue: minutes > 1
                ? _dialDurationLabel(minutes - 1)
                : null,
            onIncrease: minutes < maxMinutes
                ? () => onChanged(minutes + 1)
                : null,
            onDecrease: minutes > 1 ? () => onChanged(minutes - 1) : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanDown: (details) => update(details.localPosition),
              onPanUpdate: (details) => update(details.localPosition),
              child: CustomPaint(
                painter: _CookingTimerDialPainter(
                  minutes: minutes,
                  maxMinutes: maxMinutes,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _dialDurationLabel(minutes),
                        key: const Key('timer-dial-value'),
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '최대 ${_dialDurationLabel(maxMinutes)}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CookingTimerDialPainter extends CustomPainter {
  const _CookingTimerDialPainter({
    required this.minutes,
    required this.maxMinutes,
  });

  final int minutes;
  final int maxMinutes;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 15;
    final trackPaint = Paint()
      ..color = AppColors.line
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final progressPaint = Paint()
      ..color = AppColors.orange
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawCircle(center, radius, trackPaint);
    final progress = minutes / maxMinutes;
    const startAngle = -math.pi / 2;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      math.pi * 2 * progress,
      false,
      progressPaint,
    );

    final tickPaint = Paint()
      ..color = AppColors.muted.withValues(alpha: 0.38)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var index = 0; index < 12; index++) {
      final angle = startAngle + (math.pi * 2 * index / 12);
      final outer = Offset(
        center.dx + math.cos(angle) * (radius - 20),
        center.dy + math.sin(angle) * (radius - 20),
      );
      final inner = Offset(
        center.dx + math.cos(angle) * (radius - 27),
        center.dy + math.sin(angle) * (radius - 27),
      );
      canvas.drawLine(inner, outer, tickPaint);
    }

    final thumbAngle = startAngle + math.pi * 2 * progress;
    final thumbCenter = Offset(
      center.dx + math.cos(thumbAngle) * radius,
      center.dy + math.sin(thumbAngle) * radius,
    );
    canvas.drawCircle(
      thumbCenter,
      9,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      thumbCenter,
      6,
      Paint()
        ..color = AppColors.orange
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _CookingTimerDialPainter oldDelegate) {
    return oldDelegate.minutes != minutes ||
        oldDelegate.maxMinutes != maxMinutes;
  }
}

class _CookingTimerCard extends StatelessWidget {
  const _CookingTimerCard({
    required this.snapshot,
    required this.onSet,
    required this.onCancel,
  });

  final DeviceSnapshot snapshot;
  final VoidCallback onSet;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final timerActive = snapshot.isTimerActive;
    final canStart =
        snapshot.isCooking &&
        snapshot.connection == DeviceConnection.online &&
        snapshot.commandState != CommandState.pending;
    return _SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.navy.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.timer_rounded, color: AppColors.navy),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '자동 종료 타이머',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      timerActive ? '시간이 끝나면 조리를 종료합니다' : '원하는 시간 후 조리 종료 및 알림',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (timerActive) ...[
            Center(
              child: Text(
                _remainingTimerLabel(snapshot.remainingTimer),
                key: const Key('timer-remaining-label'),
                style: const TextStyle(
                  color: AppColors.navy,
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onCancel,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('취소'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onSet,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('시간 변경'),
                  ),
                ),
              ],
            ),
          ] else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('start-timer-button'),
                onPressed: canStart ? onSet : null,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(snapshot.isCooking ? '타이머 설정' : '조리를 시작한 뒤 설정'),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(
                Icons.schedule_rounded,
                size: 17,
                color: AppColors.muted,
              ),
              const SizedBox(width: 7),
              Text(
                '최대 연속 사용 ${_durationOptionLabel(snapshot.safetyPolicy.maxCookingDuration)}',
                style: const TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CommandFeedback extends StatelessWidget {
  const _CommandFeedback({required this.snapshot});

  final DeviceSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final pending = snapshot.commandState == CommandState.pending;
    final failed = snapshot.commandState == CommandState.failed;
    final color = failed
        ? AppColors.red
        : pending
        ? AppColors.orange
        : AppColors.green;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          if (pending)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          else
            Icon(
              failed ? Icons.error_outline_rounded : Icons.check_circle_outline,
              color: color,
              size: 18,
            ),
          const SizedBox(width: 9),
          Text(
            snapshot.commandMessage,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _TemperatureChartCard extends StatelessWidget {
  const _TemperatureChartCard({required this.snapshot});

  final DeviceSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    return _SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '실시간 온도',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '최근 40분',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.show_chart_rounded, color: AppColors.orange),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 130,
            width: double.infinity,
            child: CustomPaint(
              painter: _TemperatureChartPainter(
                snapshot.temperatureHistory,
                limit: snapshot.safetyPolicy.temperatureProtectionEnabled
                    ? snapshot.safetyPolicy.temperatureLimitCelsius
                    : null,
              ),
            ),
          ),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '40분 전',
                style: TextStyle(color: AppColors.muted, fontSize: 10),
              ),
              Text(
                '현재',
                style: TextStyle(color: AppColors.muted, fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TemperatureChartPainter extends CustomPainter {
  const _TemperatureChartPainter(this.values, {this.limit});

  static const double gridStep = 25;
  static const double _leftLabelWidth = 34;

  final List<double> values;
  final double? limit;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    final valuesMin = values.reduce(math.min);
    final valuesMax = values.reduce(math.max);
    final rawMin = limit == null ? valuesMin : math.min(valuesMin, limit!);
    final rawMax = limit == null ? valuesMax : math.max(valuesMax, limit!);

    // 25도 단위로 딱 떨어지는 눈금선을 그리기 위해, 실제 값 범위를 25의
    // 배수로 넉넉하게 확장한다 (예: 118~212도 -> 100~225도 눈금).
    final minValue = (rawMin / gridStep).floor() * gridStep;
    var maxValue = (rawMax / gridStep).ceil() * gridStep;
    if (maxValue <= minValue) maxValue = minValue + gridStep;
    final range = maxValue - minValue;

    final chartLeft = _leftLabelWidth;
    final chartWidth = size.width - chartLeft;

    double yFor(double value) {
      final normalized = (value - minValue) / range;
      return size.height - (normalized * (size.height - 14)) - 7;
    }

    final gridPaint = Paint()
      ..color = AppColors.line
      ..strokeWidth = 1;
    final labelStyle = const TextStyle(color: AppColors.muted, fontSize: 10);

    for (
      var gridValue = minValue;
      gridValue <= maxValue + 0.001;
      gridValue += gridStep
    ) {
      final y = yFor(gridValue);
      canvas.drawLine(Offset(chartLeft, y), Offset(size.width, y), gridPaint);
      final textPainter = TextPainter(
        text: TextSpan(text: '${gridValue.round()}°', style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: chartLeft);
      textPainter.paint(
        canvas,
        Offset(
          0,
          (y - textPainter.height / 2).clamp(
            0,
            size.height - textPainter.height,
          ),
        ),
      );
    }

    if (limit != null) {
      final limitY = yFor(limit!);
      canvas.drawLine(
        Offset(chartLeft, limitY),
        Offset(size.width, limitY),
        Paint()
          ..color = AppColors.red.withValues(alpha: 0.55)
          ..strokeWidth = 1.5,
      );
    }

    final path = Path();
    for (var index = 0; index < values.length; index++) {
      final x = chartLeft + chartWidth * index / (values.length - 1);
      final y = yFor(values[index]);
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final linePaint = Paint()
      ..color = AppColors.orange
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    final lastX = chartLeft + chartWidth;
    final lastY = yFor(values.last);
    canvas.drawCircle(
      Offset(lastX, lastY),
      5,
      Paint()..color = AppColors.orange,
    );
  }

  @override
  bool shouldRepaint(covariant _TemperatureChartPainter oldDelegate) {
    return oldDelegate.values != values || oldDelegate.limit != limit;
  }
}

class _SurfaceCard extends StatelessWidget {
  const _SurfaceCard({
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.line),
      ),
      child: child,
    );
  }
}

String _timeAgo(DateTime time) {
  final difference = DateTime.now().difference(time);
  if (difference.inMinutes < 1) return '방금 업데이트';
  if (difference.inHours < 1) return '${difference.inMinutes}분 전 업데이트';
  return '${difference.inHours}시간 전 업데이트';
}

String _dateTimeLabel(DateTime time) {
  final now = DateTime.now();
  final sameDay =
      now.year == time.year && now.month == time.month && now.day == time.day;
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return sameDay
      ? '오늘 $hour:$minute'
      : '${time.month}/${time.day} $hour:$minute';
}

String _elapsedLabel(Duration duration) {
  if (duration.inHours > 0) {
    final minutes = duration.inMinutes.remainder(60);
    return '${duration.inHours}시간 $minutes분';
  }
  return '${math.max(1, duration.inMinutes)}분';
}

String _remainingTimerLabel(Duration duration) {
  final hasPartialSecond = duration.inMilliseconds.remainder(1000) > 0;
  final totalSeconds = duration.inSeconds + (hasPartialSecond ? 1 : 0);
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final minuteText = minutes.toString().padLeft(2, '0');
  final secondText = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:$minuteText:$secondText';
  }
  return '$minuteText:$secondText';
}

String _durationOptionLabel(Duration duration) {
  if (duration.inHours > 0 && duration.inMinutes.remainder(60) == 0) {
    return '${duration.inHours}시간';
  }
  return '${duration.inMinutes}분';
}

String _dialDurationLabel(int minutes) {
  final hours = minutes ~/ 60;
  final remainingMinutes = minutes.remainder(60);
  if (hours == 0) return '$minutes분';
  if (remainingMinutes == 0) return '$hours시간';
  return '$hours시간 $remainingMinutes분';
}
