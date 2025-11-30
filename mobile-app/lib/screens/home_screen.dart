// lib/screens/home_screen.dart
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../widgets/home_button.dart';
import 'schedules_list_screen.dart';
import 'manual_feed_screen.dart';
import 'stats_home_screen.dart';

const double _kHomeButtonSize = 170.0;

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.baseUrl,
    required this.onChangeBaseUrl,
    required this.onOpenSetup,
  });

  final String baseUrl;
  final Future<void> Function(String) onChangeBaseUrl;
  final Future<void> Function() onOpenSetup;

  static const routeName = '/';

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  double? _fillPercent; // 0..100
  bool _loadingLevel = false;
  bool _levelError = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _fetchLevel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _fetchLevel());
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.baseUrl != widget.baseUrl) {
      _fetchLevel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _fetchLevel() async {
    final base = widget.baseUrl.trim();
    if (base.isEmpty) return;

    final normalized = base.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$normalized/level');

    setState(() {
      _loadingLevel = true;
      _levelError = false;
    });

    try {
      final resp = await http.get(uri).timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final raw = (data['fill_percent'] ?? data['fillPercent']);
        final fill = raw is num ? raw.toDouble() : null;

        setState(() {
          _fillPercent = fill;
          _levelError = false;
          _loadingLevel = false;
        });
      } else {
        setState(() {
          _levelError = true;
          _loadingLevel = false;
        });
      }
    } catch (_) {
      setState(() {
        _levelError = true;
        _loadingLevel = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Strona domowa'),
        actions: [
          const HomeButton(),
          IconButton(
            tooltip: 'Pierwsze uruchomienie / reset Wi-Fi karmnika',
            icon: const Icon(Icons.wifi),
            onPressed: () {
              widget.onOpenSetup();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 4 кругa расположены диагональю
                Column(
                  children: [
                    // 1: Harmonogramy – сверху справа
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Transform.translate(
                          offset: const Offset(55, -7),
                          child: _HomeBigButton(
                            label: 'Harmonogramy',
                            icon: Icons.access_time,
                            onTap: () {
                              Navigator.of(context).pushNamed(
                                  SchedulesListScreen.routeName);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // 2: Manualne – левее ниже
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Transform.translate(
                          offset: const Offset(-63, 0),
                          child: _HomeBigButton(
                            label: 'Manualne wydanie\nkarmy',
                            icon: Icons.pets,
                            onTap: () {
                              Navigator.of(context).pushNamed(
                                ManualFeedScreen.routeName,
                                arguments: widget.baseUrl,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // 3: Statystyki – справа ниже
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Transform.translate(
                          offset: const Offset(55, 7),
                          child: _HomeBigButton(
                            label: 'Statystyki',
                            icon: Icons.bar_chart,
                            onTap: () {
                              Navigator.of(context)
                                  .pushNamed(StatsHomeScreen.routeName);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // 4: Poziom karmy – слева внизу, чуть больше
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Transform.translate(
                          offset: const Offset(-60, 15),
                          child: SizedBox(
                            width: _kHomeButtonSize * 1.15,
                            height: _kHomeButtonSize * 1.15,
                            child: FeedLevelGauge(
                              fillPercent: _fillPercent,
                              isLoading: _loadingLevel,
                              hasError: _levelError,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeBigButton extends StatelessWidget {
  const _HomeBigButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(_kHomeButtonSize / 2),
      child: Container(
        width: _kHomeButtonSize,
        height: _kHomeButtonSize,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.blue,
          boxShadow: [
            BoxShadow(
              blurRadius: 12,
              offset: const Offset(0, 4),
              color: Colors.black.withOpacity(0.4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 52, color: Colors.white),
            const SizedBox(height: 12),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Полукруглый индикатор уровня корма.
/// Полукруг сверху, внутри – проценты и надпись "Poziom karmy".
/// При błędzie połączenia pokazuje ostatnią wartość + czerwony napis.
class FeedLevelGauge extends StatelessWidget {
  const FeedLevelGauge({
    super.key,
    required this.fillPercent,
    required this.isLoading,
    required this.hasError,
  });

  final double? fillPercent;
  final bool isLoading; // Сейчас не используем, но оставляем на будущее
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasValue = fillPercent != null && fillPercent! >= 0;

    final value = hasValue ? fillPercent!.clamp(0, 100) : 0.0;
    final factor = value / 100.0;

    Color color;
    if (!hasValue) {
      color = Colors.grey.shade600;
    } else {
      color = Color.lerp(Colors.red, Colors.green, factor)!;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = math.min(constraints.maxWidth, constraints.maxHeight);
        final strokeWidth = size * 0.18;

        return Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(size),
              painter: _GaugePainter(
                factor: factor,
                color: color,
                strokeWidth: strokeWidth,
                backgroundColor:
                    theme.colorScheme.onSurface.withOpacity(0.12),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  hasValue ? '${value.toStringAsFixed(0)}%' : '--',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Poziom karmy',
                  style: TextStyle(fontSize: 13),
                ),
                if (hasError) ...[
                  const SizedBox(height: 2),
                  const Text(
                    'Nie ma połączenia z karmnikiem',
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.redAccent,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({
    required this.factor,
    required this.color,
    required this.strokeWidth,
    required this.backgroundColor,
  });

  final double factor; // 0..1
  final Color color;
  final double strokeWidth;
  final Color backgroundColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius - strokeWidth);

    final bgPaint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final fgPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    // półokrąg u góry – końce skierowane w dół
    canvas.drawArc(
      rect,
      -math.pi, // od lewej
      math.pi,  // do prawej (180°)
      false,
      bgPaint,
    );

    if (factor > 0) {
      canvas.drawArc(
        rect,
        -math.pi,
        math.pi * factor,
        false,
        fgPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) {
    return oldDelegate.factor != factor ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.backgroundColor != backgroundColor;
  }
}
