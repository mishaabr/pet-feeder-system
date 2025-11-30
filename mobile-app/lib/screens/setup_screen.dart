// lib/screens/setup_screen.dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../widgets/home_button.dart';

/// Ekran do pierwszego uruchomienia ESP32
/// oraz ręcznej zmiany adresu karmnika.
///
/// 1) Telefon łączymy z Wi-Fi "FeederSetup".
/// 2) Wysyłamy do ESP32 /setup z SSID i hasłem domowej sieci.
/// 3) Po zapisaniu konfiguracji ESP32 robi restart i podłącza się do domu.
/// 4) W aplikacji zapamiętujemy adres karmnika (np. http://feeder.local).
/// 5) Дополнительно: можно синхронизировать время RTC через /time/set.
class SetupScreen extends StatefulWidget {
  const SetupScreen({
    super.key,
    required this.initialFeederBaseUrl,
  });

  /// Aktualnie zapisany adres karmnika (np. http://feeder.local).
  final String initialFeederBaseUrl;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  // adres ESP32 w trybie AP (FeederSetup)
  late TextEditingController _apAddressController;

  // SSID i hasło domowej sieci
  final _ssidController = TextEditingController();
  final _passController = TextEditingController();

  // adres karmnika w sieci domowej (http://feeder.local)
  late TextEditingController _feederAddressController;

  bool _sending = false;
  String? _lastError;
  String? _lastInfo;

  @override
  void initState() {
    super.initState();
    _apAddressController =
        TextEditingController(text: 'http://192.168.4.1');
    _feederAddressController =
        TextEditingController(text: widget.initialFeederBaseUrl);
  }

  @override
  void dispose() {
    _apAddressController.dispose();
    _ssidController.dispose();
    _passController.dispose();
    _feederAddressController.dispose();
    super.dispose();
  }

  String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  /// Wysyła konfigurację Wi-Fi do ESP32 działającego jako AP (FeederSetup).
  Future<void> _sendConfigToFeeder() async {
    final apBase = _normalizeBaseUrl(_apAddressController.text);
    final ssid = _ssidController.text.trim();
    final pass = _passController.text.trim();
    final feederAddress = _normalizeBaseUrl(_feederAddressController.text);

    if (apBase.isEmpty || ssid.isEmpty) {
      setState(() {
        _lastError =
            'Podaj adres AP (FeederSetup) i SSID domowej sieci Wi-Fi.';
        _lastInfo = null;
      });
      return;
    }

    final uri = Uri.parse('$apBase/setup');

    setState(() {
      _sending = true;
      _lastError = null;
      _lastInfo = 'Wysyłam konfigurację Wi-Fi do ESP32...';
    });

    try {
      final response = await http
          .post(
            uri,
            body: {
              'ssid': ssid,
              'pass': pass,
            },
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        setState(() {
          _lastError = null;
          _lastInfo =
              'Konfiguracja została wysłana.\n'
              'ESP32 zapisze dane, zrobi restart i spróbuje połączyć się z domową siecią.\n\n'
              'Teraz przełącz telefon na domowe Wi-Fi i kliknij '
              '"Zapisz tylko adres karmnika".';
        });

        // mała pauza, żeby użytkownik zobaczył komunikat
        await Future.delayed(const Duration(seconds: 2));

        if (mounted) {
          Navigator.of(context).pop<String>(feederAddress);
        }
      } else {
        setState(() {
          _lastError =
              'ESP32 zwrócił kod ${response.statusCode}: ${response.body}';
          _lastInfo = null;
        });
      }
    } on TimeoutException catch (_) {
      setState(() {
        _lastError =
            'Timeout przy łączeniu z ESP32.\n'
            'Sprawdź, czy na pewno jesteś w sieci "FeederSetup" i adres AP jest poprawny.';
        _lastInfo = null;
      });
    } catch (e) {
      setState(() {
        _lastError = 'Błąd przy wysyłaniu konfiguracji: $e';
        _lastInfo = null;
      });
    } finally {
      setState(() {
        _sending = false;
      });
    }
  }

  /// Zapisuje tylko adres karmnika (gdy ESP32 jest już skonfigurowany).
  void _saveOnlyFeederAddress() {
    final feederAddress = _normalizeBaseUrl(_feederAddressController.text);
    if (feederAddress.isEmpty) {
      setState(() {
        _lastError = 'Podaj adres karmnika (np. http://feeder.local).';
        _lastInfo = null;
      });
      return;
    }
    Navigator.of(context).pop<String>(feederAddress);
  }

  /// Синхронизация времени RTC DS3231 с текущим временем телефона.
  Future<void> _syncRtcTime() async {
    final feederBase = _normalizeBaseUrl(_feederAddressController.text);
    if (feederBase.isEmpty) {
      setState(() {
        _lastError =
            'Podaj adres karmnika (np. http://feeder.local), żeby ustawić czas.';
        _lastInfo = null;
      });
      return;
    }

    final uri = Uri.parse('$feederBase/time/set');
    final now = DateTime.now();

    final payload = jsonEncode({
      'year': now.year,
      'month': now.month,
      'day': now.day,
      'hour': now.hour,
      'minute': now.minute,
      'second': now.second,
    });

    setState(() {
      _lastError = null;
      _lastInfo = 'Ustawiam czas RTC w karmniku...';
    });

    try {
      final resp = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: payload,
      );

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        setState(() {
          _lastInfo = 'Czas karmnika został zsynchronizowany.';
          _lastError = null;
        });
      } else {
        setState(() {
          _lastError =
              'Błąd ustawiania czasu (HTTP ${resp.statusCode}).';
          _lastInfo = null;
        });
      }
    } catch (e) {
      setState(() {
        _lastError =
            'Nie udało się połączyć z karmnikiem przy ustawianiu czasu: $e';
        _lastInfo = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pierwsze uruchomienie / reset Wi-Fi'),
        actions: const [
          HomeButton(),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Krok 1. Połącz się z Wi-Fi "FeederSetup"',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _apAddressController,
                decoration: const InputDecoration(
                  labelText: 'Adres ESP32 w trybie AP',
                  helperText: 'Domyślnie http://192.168.4.1',
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Krok 2. Podaj dane domowej sieci Wi-Fi',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ssidController,
                decoration: const InputDecoration(
                  labelText: 'SSID (nazwa sieci)',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _passController,
                decoration: const InputDecoration(
                  labelText: 'Hasło (może być puste)',
                ),
                obscureText: true,
              ),
              const SizedBox(height: 16),
              const Text(
                'Krok 3. Adres karmnika w sieci domowej',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _feederAddressController,
                decoration: const InputDecoration(
                  labelText: 'Adres karmnika (np. http://feeder.local)',
                ),
              ),
              const SizedBox(height: 16),
              if (_lastError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _lastError!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
              if (_lastInfo != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _lastInfo!,
                    style: const TextStyle(color: Colors.tealAccent),
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _sending ? null : _sendConfigToFeeder,
                  child: _sending
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child:
                              CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Wyślij ustawienia do ESP32'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonal(
                  onPressed: _saveOnlyFeederAddress,
                  child: const Text('Zapisz tylko adres karmnika'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: _syncRtcTime,
                  icon: const Icon(Icons.access_time),
                  label: const Text('Synchronizować czas karmnika'),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Tip: jeśli karmnik jest już skonfigurowany w domowej sieci,\n'
                'wystarczy tutaj wpisać jego adres (najczęściej http://feeder.local)\n'
                'i kliknąć przycisk "Zapisz tylko adres karmnika".',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
