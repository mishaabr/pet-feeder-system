// lib/screens/manual_feed_screen.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/feed_log_storage.dart';
import '../widgets/home_button.dart';

class ManualFeedScreen extends StatefulWidget {
  const ManualFeedScreen({
    super.key,
    required this.baseUrl,
  });

  final String baseUrl;

  static const routeName = '/manual_feed';

  @override
  State<ManualFeedScreen> createState() => _ManualFeedScreenState();
}

class _ManualFeedScreenState extends State<ManualFeedScreen> {
  final _gramsController = TextEditingController();
  bool _sending = false;
  String? _error;
  String? _info;

  final _logStorage = FeedLogStorage();

  @override
  void dispose() {
    _gramsController.dispose();
    super.dispose();
  }

  Future<void> _sendFeedRequest() async {
    final text = _gramsController.text.trim();
    final grams = int.tryParse(text);

    if (grams == null || grams <= 0) {
      setState(() {
        _error = 'Podaj poprawną ilość gramów (> 0).';
        _info = null;
      });
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
      _info = 'Wysyłam polecenie wydania $grams g...';
    });

    try {
      final uri =
          Uri.parse('${widget.baseUrl}/feed?grams=$grams');

      final resp =
          await http.post(uri).timeout(const Duration(seconds: 5));

      if (resp.statusCode == 200) {
        // log do bazy
        await _logStorage.addManual(grams);

        setState(() {
          _info =
              'Polecenie wydania $grams g zostało wysłane do karmnika.';
        });
      } else {
        setState(() {
          _error =
              'Błąd ${resp.statusCode}: ${resp.body}';
          _info = null;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Błąd zapytania: $e';
        _info = null;
      });
    } finally {
      setState(() {
        _sending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manualne wydanie karmy'),
        actions: const [HomeButton()],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Wpisz ile gramów karmy chcesz wydać.\n'
                'Porcja zostanie podana według skalibrowanej prędkości ślimaka.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _gramsController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: false),
                decoration: const InputDecoration(
                  labelText: 'Ilość karmy [g]',
                ),
              ),
              const SizedBox(height: 24),
              if (_error != null)
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.redAccent),
                ),
              if (_info != null)
                Text(
                  _info!,
                  style: const TextStyle(color: Colors.tealAccent),
                ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _sending ? null : _sendFeedRequest,
                  child: _sending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Wydaj karmę'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
