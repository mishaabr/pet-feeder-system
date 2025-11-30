// lib/screens/analytics_screen.dart
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

import '../widgets/home_button.dart';
import '../models/feed_log_entry.dart';
import '../services/feed_log_storage.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  static const routeName = '/analytics';

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  final FeedLogStorage _storage = FeedLogStorage();

  FeedLogPeriod _period = FeedLogPeriod.week;

  bool _loading = true;
  Map<String, dynamic> _stats = {};
  List<FeedLogEntry> _entries = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
    });

    final stats = await _storage.analytics(_period);
    final entries = await _storage.loadByPeriod(_period);

    setState(() {
      _stats = stats;
      _entries = entries;
      _loading = false;
    });
  }

  String _periodLabel(FeedLogPeriod p) {
    switch (p) {
      case FeedLogPeriod.day:
        return 'Dzień';
      case FeedLogPeriod.week:
        return 'Tydzień';
      case FeedLogPeriod.month:
        return 'Miesiąc';
      case FeedLogPeriod.year:
        return 'Rok';
      case FeedLogPeriod.all:
        return 'Cały okres';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Analityka'),
        actions: const [HomeButton()],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              // wybór okresu
              Row(
                children: [
                  const Text(
                    'Okres:',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<FeedLogPeriod>(
                      value: _period,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      items: FeedLogPeriod.values
                          .map(
                            (p) => DropdownMenuItem(
                              value: p,
                              child: Text(_periodLabel(p)),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val == null) return;
                        setState(() => _period = val);
                        _loadData();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (_loading)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_entries.isEmpty)
                const Expanded(
                  child: Center(
                    child: Text('Brak danych dla wybranego okresu.'),
                  ),
                )
              else
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        _buildSummaryCards(context),
                        const SizedBox(height: 20),
                        _buildCharts(context),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryCards(BuildContext context) {
  final totalGrams =
      (_stats['totalGrams'] as num?)?.toDouble() ?? 0.0;
  final count =
      (_stats['countFeedings'] as num?)?.toInt() ?? 0;
  final totalSeconds =
      (_stats['totalSeconds'] as num?)?.toDouble() ?? 0.0;

  final avgPortion = count > 0 ? totalGrams / count : 0.0;

  String formatDuration(double secs) {
    final s = secs.round();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final r = s % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${r}s';
    return '${r}s';
  }

  return Column(
    children: [
      Row(
        children: [
          Expanded(
            child: _StatCard(
              label: 'Łączna ilość karmy',
              value: '${totalGrams.toStringAsFixed(0)} g',
              icon: Icons.scale,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _StatCard(
              label: 'Liczba karmień',
              value: '$count',
              icon: Icons.fastfood,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _StatCard(
              label: 'Łączny czas pracy silnika',
              value: formatDuration(totalSeconds),
              icon: Icons.timer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _StatCard(
              label: 'Średnia porcja',
              value: '${avgPortion.toStringAsFixed(1)} g',
              icon: Icons.pie_chart,
            ),
          ),
        ],
      ),
    ],
  );
}

  Widget _buildCharts(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Ilość karmy na dzień',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 200, // сделали график ниже
          child: _buildPerDayChart(),
        ),
        const SizedBox(height: 24),
        const Text(
          'Liczba karmień wg źródła',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 160, // второй компактный график
          child: _buildSourceChart(),
        ),
      ],
    );
  }

  /// Wykres słupkowy: suma gramów na każdy dzień.
  Widget _buildPerDayChart() {
    if (_entries.isEmpty) {
      return const Center(child: Text('Brak danych'));
    }

    // grupujemy po dacie (yyyy-mm-dd)
    final Map<DateTime, double> gramsPerDay = {};
    for (final e in _entries) {
      final d = DateTime(e.timestamp.year, e.timestamp.month, e.timestamp.day);
      gramsPerDay[d] = (gramsPerDay[d] ?? 0) + e.grams.toDouble();
    }

    final days = gramsPerDay.keys.toList()
      ..sort((a, b) => a.compareTo(b));

    final maxY = gramsPerDay.values.isEmpty
        ? 0.0
        : gramsPerDay.values.reduce((a, b) => a > b ? a : b) * 1.2;

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: maxY == 0 ? 10 : maxY,
        gridData: FlGridData(show: true),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              interval: (maxY / 4).clamp(1, double.infinity),
              getTitlesWidget: (value, meta) => Text(
                value.toInt().toString(),
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= days.length) {
                  return const SizedBox.shrink();
                }
                final d = days[index];
                return Text(
                  '${d.day}.${d.month}',
                  style: const TextStyle(fontSize: 10),
                );
              },
            ),
          ),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        barGroups: List.generate(days.length, (i) {
          final d = days[i];
          final g = gramsPerDay[d] ?? 0;
          return BarChartGroupData(
            x: i,
            barRods: [
              BarChartRodData(
                toY: g,
              ),
            ],
          );
        }),
      ),
    );
  }

  /// Drugi wykres: liczba karmień manual vs auto.
  Widget _buildSourceChart() {
    int manual = 0;
    int autoCount = 0;

    for (final e in _entries) {
      if (e.source == 'manual') {
        manual++;
      } else if (e.source == 'auto') {
        autoCount++;
      }
    }

    final maxCount = [manual, autoCount, 1]
        .reduce((a, b) => a > b ? a : b)
        .toDouble();

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: maxCount == 0 ? 1 : maxCount * 1.2,
        gridData: FlGridData(show: true),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              interval: (maxCount / 4).clamp(1, double.infinity),
              getTitlesWidget: (value, meta) => Text(
                value.toInt().toString(),
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              getTitlesWidget: (value, meta) {
                switch (value.toInt()) {
                  case 0:
                    return const Text('Manual', style: TextStyle(fontSize: 10));
                  case 1:
                    return const Text('Auto', style: TextStyle(fontSize: 10));
                }
                return const SizedBox.shrink();
              },
            ),
          ),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        barGroups: [
          BarChartGroupData(
            x: 0,
            barRods: [BarChartRodData(toY: manual.toDouble())],
          ),
          BarChartGroupData(
            x: 1,
            barRods: [BarChartRodData(toY: autoCount.toDouble())],
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: theme.colorScheme.surfaceVariant.withOpacity(0.2),
      ),
      child: Row(
        children: [
          Icon(icon, size: 28),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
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
