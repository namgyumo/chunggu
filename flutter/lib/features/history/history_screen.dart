import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/cooking_session.dart';
import '../../core/repositories/device_repository.dart';

enum _HistoryFilter { all, safe, attention }

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.repository});

  final DeviceRepository repository;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  _HistoryFilter _filter = _HistoryFilter.all;

  @override
  Widget build(BuildContext context) {
    final sessions = widget.repository.sessions
        .where((session) {
          return switch (_filter) {
            _HistoryFilter.all => true,
            _HistoryFilter.safe => session.wasStoppedSafely,
            _HistoryFilter.attention => !session.wasStoppedSafely,
          };
        })
        .toList(growable: false);

    return SafeArea(
      child: CustomScrollView(
        key: const PageStorageKey('history-scroll'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
            sliver: SliverList.list(
              children: [
                Text('이력', style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 5),
                Text(
                  '조리 및 센서 기록을 확인하세요',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: AppColors.muted),
                ),
                const SizedBox(height: 22),
                _HistorySummary(sessions: widget.repository.sessions),
                const SizedBox(height: 18),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterButton(
                        label: '전체',
                        selected: _filter == _HistoryFilter.all,
                        onTap: () =>
                            setState(() => _filter = _HistoryFilter.all),
                      ),
                      const SizedBox(width: 8),
                      _FilterButton(
                        label: '정상 종료',
                        selected: _filter == _HistoryFilter.safe,
                        onTap: () =>
                            setState(() => _filter = _HistoryFilter.safe),
                      ),
                      const SizedBox(width: 8),
                      _FilterButton(
                        label: '주의 필요',
                        selected: _filter == _HistoryFilter.attention,
                        onTap: () =>
                            setState(() => _filter = _HistoryFilter.attention),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (sessions.isEmpty)
                  const _EmptyHistory()
                else
                  ...sessions.map(
                    (session) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _SessionCard(session: session),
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

class _HistorySummary extends StatelessWidget {
  const _HistorySummary({required this.sessions});

  final List<CookingSession> sessions;

  @override
  Widget build(BuildContext context) {
    final totalMinutes = sessions.fold<int>(
      0,
      (total, session) => total + session.durationMinutes,
    );
    final maxTemperature = sessions.fold<double>(
      0,
      (current, session) =>
          session.maxTemperature > current ? session.maxTemperature : current,
    );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SummaryValue(value: '${sessions.length}회', label: '최근 조리'),
          ),
          Container(width: 1, height: 40, color: Colors.white24),
          Expanded(
            child: _SummaryValue(value: '$totalMinutes분', label: '누적 시간'),
          ),
          Container(width: 1, height: 40, color: Colors.white24),
          Expanded(
            child: _SummaryValue(
              value: '${maxTemperature.toStringAsFixed(0)}°C',
              label: '최고 온도',
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(color: Colors.white60, fontSize: 11),
        ),
      ],
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.navy : Colors.white,
      borderRadius: BorderRadius.circular(30),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(30),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(
              color: selected ? AppColors.navy : AppColors.line,
            ),
            borderRadius: BorderRadius.circular(30),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : AppColors.muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.session});

  final CookingSession session;

  @override
  Widget build(BuildContext context) {
    final safe = session.wasStoppedSafely;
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (safe ? AppColors.green : AppColors.orange).withValues(
                    alpha: 0.1,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  safe ? Icons.restaurant_rounded : Icons.warning_amber_rounded,
                  color: safe ? AppColors.green : AppColors.orange,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _dayLabel(session.startedAt),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      safe ? '정상적으로 종료됨' : '과열 차단 기록 있음',
                      style: TextStyle(
                        color: safe ? AppColors.green : AppColors.orange,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '${session.durationMinutes}분',
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _SessionTimePoint(
                    icon: Icons.play_circle_outline_rounded,
                    label: '시작',
                    value: _dateTimeLabel(session.startedAt),
                    color: AppColors.orange,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    color: AppColors.muted,
                    size: 18,
                  ),
                ),
                Expanded(
                  child: _SessionTimePoint(
                    icon: Icons.stop_circle_outlined,
                    label: '종료',
                    value: _dateTimeLabel(session.endedAt),
                    color: safe ? AppColors.green : AppColors.red,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _SessionMetric(
                  icon: Icons.thermostat_rounded,
                  label: '최고 온도',
                  value: '${session.maxTemperature.toStringAsFixed(0)}°C',
                ),
              ),
              Expanded(
                child: _SessionMetric(
                  icon: Icons.tune_rounded,
                  label: '평균 화력',
                  value: '${session.averageHeatLevel.toStringAsFixed(1)}단',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SessionTimePoint extends StatelessWidget {
  const _SessionTimePoint({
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

class _SessionMetric extends StatelessWidget {
  const _SessionMetric({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: AppColors.muted, size: 18),
        const SizedBox(width: 7),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: AppColors.muted, fontSize: 10),
            ),
            Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ],
        ),
      ],
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 60),
      child: Column(
        children: [
          Icon(
            Icons.history_toggle_off_rounded,
            color: AppColors.muted,
            size: 42,
          ),
          SizedBox(height: 12),
          Text('조건에 맞는 기록이 없습니다'),
        ],
      ),
    );
  }
}

String _dayLabel(DateTime date) {
  final now = DateTime.now();
  final isToday =
      now.year == date.year && now.month == date.month && now.day == date.day;
  if (isToday) return '오늘 조리';
  return '${date.month}월 ${date.day}일 조리';
}

String _dateTimeLabel(DateTime date) {
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${date.month}/${date.day} $hour:$minute';
}
