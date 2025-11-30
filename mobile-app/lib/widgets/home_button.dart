// lib/widgets/home_button.dart
import 'package:flutter/material.dart';

/// Mały wspólny widget, który z każdego ekranu wraca na główny.
/// Używam popUntil, żeby wyczyścić stos routów.
class HomeButton extends StatelessWidget {
  const HomeButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Powrót na ekran główny',
      icon: const Icon(Icons.home),
      onPressed: () {
        Navigator.of(context).popUntil((route) => route.isFirst);
      },
    );
  }
}
