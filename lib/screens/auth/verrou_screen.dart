import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../l10n/traduction.dart';
import '../../providers/auth_provider.dart';
import '../../services/anprent_service.dart';

/// Écran de verrou par empreinte.
/// Path : lib/screens/auth/verrou_screen.dart
///
/// Affiché quand l'app est rouverte avec une session existante et que
/// l'utilisateur a activé « Déverrouiller avec l'empreinte ». La fenêtre
/// d'empreinte s'ouvre tout de suite ; si elle est fermée ou échoue, la
/// personne peut réessayer ou se connecter avec un autre compte.
class VerrouScreen extends StatefulWidget {
  const VerrouScreen({super.key});

  @override
  State<VerrouScreen> createState() => _VerrouScreenState();
}

class _VerrouScreenState extends State<VerrouScreen> {
  bool _enCours = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _verifier());
  }

  Future<void> _verifier() async {
    if (_enCours) return;
    setState(() => _enCours = true);
    final ok = await AnprentService.verifier();
    if (!mounted) return;
    setState(() => _enCours = false);
    if (ok) {
      final auth = context.read<AuthProvider>();
      auth.deverrouiller();
      context.go(auth.isSeller ? '/vendor/dashboard' : '/client/home');
    }
  }

  Future<void> _autreCompte() async {
    await context.read<AuthProvider>().signOut();
    if (!mounted) return;
    context.go('/role-selection');
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Scaffold(
      backgroundColor: const Color(0xFF0D2B5E),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            children: [
              const Spacer(),
              Image.asset('assets/images/logo.png', height: 90,
                  errorBuilder: (_, __, ___) => const SizedBox(height: 90)),
              const SizedBox(height: 24),
              Text(context.tr('Bonjour {nom}', {'nom': auth.prenom}),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 22,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(context.tr('Utilisez votre empreinte pour ouvrir votre compte'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 14)),
              const SizedBox(height: 40),
              IconButton(
                iconSize: 72,
                color: Colors.white,
                icon: const Icon(Icons.fingerprint),
                onPressed: _enCours ? null : _verifier,
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0D2B5E),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _enCours ? null : _verifier,
                  child: Text(context.tr('Déverrouiller'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _autreCompte,
                child: Text(context.tr('Se connecter avec un autre compte'),
                    style: const TextStyle(color: Colors.white70)),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
