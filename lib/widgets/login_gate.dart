import '../config.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../screens/auth_screen.dart';

/// Le visiteur doit être connecté pour cette action (commander, écrire…).
/// Renvoie true si l'utilisateur est (ou vient d'être) connecté.
Future<bool> requireLogin(BuildContext context, String reason) async {
  if (AuthService.current != null) return true;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.lock_open_rounded, size: 40),
          const SizedBox(height: 8),
          const Text('Connectez-vous pour continuer',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 6),
          Text(reason, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => Navigator.pop(c, 'register'),
            child: const Text('Créer un compte (gratuit)'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => Navigator.pop(c, 'login'),
            child: const Text('J\'ai déjà un compte'),
          ),
          const SizedBox(height: 4),
          const Text('Votre panier est gardé.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 12.5)),
        ]),
      ),
    ),
  );
  if (choice == null || !context.mounted) return false;
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => AuthScreen(asPage: true, startRegister: choice == 'register', reason: reason),
  ));
  return ok == true || AuthService.current != null;
}

/// Petit bouton « Se connecter » en haut du catalogue.
class LoginChip extends StatelessWidget {
  final Color color;
  /// Bouton plein (vert) pour les en-têtes clairs.
  final bool filled;
  const LoginChip({super.key, this.color = Colors.white, this.filled = false});

  @override
  Widget build(BuildContext context) => TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: filled ? Colors.white : color,
          backgroundColor: filled ? AppConfig.green : null,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          visualDensity: VisualDensity.compact,
          side: filled ? BorderSide.none : BorderSide(color: color.withOpacity(0.6)),
          shape: const StadiumBorder(),
        ),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const AuthScreen(asPage: true))),
        icon: const Icon(Icons.person_outline, size: 18),
        label: const Text('Se connecter',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      );
}
