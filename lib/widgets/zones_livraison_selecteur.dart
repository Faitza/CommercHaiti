import 'package:flutter/material.dart';
import '../constants/zones.dart';
import '../services/valeurs_partagees_service.dart';
import 'choix_avec_ajout.dart';

/// Choix des zones de livraison — vendeur
/// Path : lib/widgets/zones_livraison_selecteur.dart
///
/// Menu déroulant des zones (celles de l'app, Zones.toutes, puis celles
/// que d'autres vendeurs ont ajoutées) et champ pour écrire une autre
/// zone si elle n'y est pas. Les zones choisies s'affichent en dessous,
/// chacune avec une croix pour la retirer. Utilisé à la création de la
/// boutique (create_shop_screen.dart) et dans sa modification
/// (vendor_edit_shop_screen.dart). La liste `zones` appartient à l'écran
/// parent, prévenu à chaque changement via `onChanged`.
class ZonesLivraisonSelecteur extends StatefulWidget {
  final List<String> zones;
  final ValueChanged<List<String>> onChanged;
  final bool isDark;

  const ZonesLivraisonSelecteur({
    super.key,
    required this.zones,
    required this.onChanged,
    required this.isDark,
  });

  @override
  State<ZonesLivraisonSelecteur> createState() =>
      _ZonesLivraisonSelecteurState();
}

class _ZonesLivraisonSelecteurState extends State<ZonesLivraisonSelecteur> {
  List<String> _options = Zones.toutes;

  @override
  void initState() {
    super.initState();
    ValeursPartageesService.charger().then((v) {
      if (mounted) setState(() => _options = v.toutesZones);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ChoixAvecAjout(
      options: _options,
      selection: widget.zones,
      onChanged: widget.onChanged,
      isDark: widget.isDark,
      libelleMenu: 'Choisir une zone',
      libelleAutre: 'Autre zone (si elle n\'est pas dans la liste)',
      messageDeja: 'Cette zone est déjà dans la liste',
    );
  }
}
