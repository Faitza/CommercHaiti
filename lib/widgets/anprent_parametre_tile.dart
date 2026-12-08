import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../l10n/traduction.dart';
import '../services/anprent_service.dart';

/// Interrupteur « Déverrouiller avec l'empreinte » (Paramètres >
/// Sécurité), pour le client comme pour le vendeur.
/// Path : lib/widgets/anprent_parametre_tile.dart
///
/// Caché si le téléphone ne sait pas vérifier d'empreinte / visage / code.
/// Pour activer, l'empreinte est demandée une première fois : on évite
/// ainsi d'activer un verrou que la personne ne pourrait pas ouvrir.
class AnprentParametreTile extends StatefulWidget {
  final bool isDark;
  const AnprentParametreTile({super.key, required this.isDark});

  @override
  State<AnprentParametreTile> createState() => _AnprentParametreTileState();
}

class _AnprentParametreTileState extends State<AnprentParametreTile> {
  bool _disponible = false;
  bool _active = false;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final disponible = await AnprentService.disponible();
    final active = await AnprentService.estActive();
    if (!mounted) return;
    setState(() {
      _disponible = disponible;
      _active = active;
    });
  }

  Future<void> _changer(bool valeur) async {
    if (valeur && !await AnprentService.verifier()) return;
    await AnprentService.activer(valeur);
    if (!mounted) return;
    setState(() => _active = valeur);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(traduire(valeur
          ? 'Empreinte activée : elle sera demandée à chaque ouverture de l\'app'
          : 'Empreinte désactivée')),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (!_disponible) return const SizedBox.shrink();
    final isDark = widget.isDark;
    return SwitchListTile(
      tileColor: AppColors.surface(isDark),
      secondary: Icon(Icons.fingerprint, color: AppColors.accentFor(isDark)),
      title: Text(context.tr('Déverrouiller avec l\'empreinte'),
          style: TextStyle(
              color: AppColors.textPrimaryFor(isDark),
              fontWeight: FontWeight.w600)),
      subtitle: Text(context.tr('Demandée à chaque ouverture de l\'app'),
          style: TextStyle(
              fontSize: 12, color: AppColors.textSecondaryFor(isDark))),
      value: _active,
      onChanged: _changer,
      activeColor: const Color(0xFF1D9E75),
    );
  }
}
