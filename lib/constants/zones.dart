import 'normaliser.dart';

/// Zones de livraison
/// Path : lib/constants/zones.dart
///
/// Liste des zones proposées dans le menu déroulant du vendeur (création
/// et modification de la boutique) et du client (formulaire de commande).
/// Un vendeur peut aussi écrire une autre zone : elle est rangée dans
/// shops.zones_livraison et proposée ensuite aux autres vendeurs (voir
/// ValeursPartageesService).
class Zones {
  Zones._();

  static const List<String> toutes = [
    'Cayes Centre', 'Cayes Nord', 'Cayes Sud',
    'Torbeck', 'Saint-Jean', 'Maniche', 'Camp-Perrin',
  ];

  /// Comparaison sans tenir compte des majuscules, des accents ni des
  /// espaces en trop, pour qu'une zone écrite à la main ("torbeck ")
  /// corresponde à la zone de la liste ("Torbeck").
  static bool memeZone(String a, String b) => Normaliser.meme(a, b);
}
