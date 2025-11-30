// lib/screens/motor_control_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../widgets/home_button.dart';

enum MotorDirection { none, cw, ccw }

class MotorControlScreen extends StatefulWidget {
  const MotorControlScreen({
    super.key,
    required this.baseUrl,
  });

  static const routeName = '/motor';

  final String baseUrl;

  @override
  State<MotorControlScreen> createState() => _MotorControlScreenState();
}

class _MotorControlScreenState extends State<MotorControlScreen> {
  MotorDirection _currentDirection = MotorDirection.none;
  bool _isRequestInProgress = false;
  String? _lastError;

  Future<void> _startMotor(MotorDirection dir) async {
    if (_isRequestInProgress) return;
    if (_currentDirection != MotorDirection.none) return;

    setState(() {
      _isRequestInProgress = true;
      _lastError = null;
    });

    try {
      final uri = Uri.parse(
        '${widget.baseUrl}/motor/start?dir=${dir == MotorDirection.cw ? 'cw' : 'ccw'}',
      );
      final resp = await http.post(uri).timeout(const Duration(seconds: 4));

      if (resp.statusCode == 200) {
        setState(() {
          _currentDirection = dir;
        });
      } else {
        setState(() {
          _lastError = 'Błąd ${resp.statusCode}: ${resp.body}';
        });
      }
    } catch (e) {
      setState(() {
        _lastError = 'Błąd zapytania (start): $e';
      });
    } finally {
      setState(() {
        _isRequestInProgress = false;
      });
    }
  }

  /// Priorytetowy stop – wysyłam go nawet, jeśli inny request jest w toku.
  Future<void> _stopMotor() async {
    setState(() {
      _isRequestInProgress = true;
      _lastError = null;
    });

    try {
      final uri = Uri.parse('${widget.baseUrl}/motor/stop');
      final resp = await http.post(uri).timeout(const Duration(seconds: 2));

      if (resp.statusCode != 200) {
        setState(() {
          _lastError = 'Błąd ${resp.statusCode}: ${resp.body}';
        });
      }
    } catch (e) {
      setState(() {
        _lastError = 'Błąd zapytania (stop): $e';
      });
    } finally {
      setState(() {
        _currentDirection = MotorDirection.none;
        _isRequestInProgress = false;
      });
    }
  }

  Widget _buildHoldButton({
    required String label,
    required IconData icon,
    required MotorDirection direction,
  }) {
    final isActive = _currentDirection == direction;

    return GestureDetector(
      onTapDown: (_) => _startMotor(direction),
      onTapUp: (_) => _stopMotor(),
      onTapCancel: _stopMotor,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: isActive ? Colors.tealAccent.withOpacity(0.3) : Colors.white10,
          border: Border.all(
            color: isActive ? Colors.tealAccent : Colors.white24,
            width: 2,
          ),
        ),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 28),
              const SizedBox(width: 12),
              Text(
                label,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _statusText {
    switch (_currentDirection) {
      case MotorDirection.none:
        return 'stop';
      case MotorDirection.cw:
        return 'obrót: do przodu';
      case MotorDirection.ccw:
        return 'obrót: do tyłu';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = _isRequestInProgress;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ręczne sterowanie karmnikiem'),
        actions: const [
          HomeButton(),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text(
                'Przytrzymaj przycisk, żeby kręcić silnikiem.\n'
                'Puść – silnik się zatrzyma.\n'
                'W danej chwili może być aktywny tylko jeden kierunek.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              if (_lastError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    _lastError!,
                    style: const TextStyle(color: Colors.redAccent),
                    textAlign: TextAlign.center,
                  ),
                ),
              const Spacer(),
              Opacity(
                opacity: isBusy ? 0.6 : 1.0,
                child: Column(
                  children: [
                    _buildHoldButton(
                      label: 'DO PRZODU',
                      icon: Icons.arrow_upward_rounded,
                      direction: MotorDirection.cw,
                    ),
                    const SizedBox(height: 24),
                    _buildHoldButton(
                      label: 'DO TYŁU',
                      icon: Icons.arrow_downward_rounded,
                      direction: MotorDirection.ccw,
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                'Stan: $_statusText',
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                'Adres karmnika: ${widget.baseUrl}',
                style: const TextStyle(fontSize: 14, color: Colors.white54),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
