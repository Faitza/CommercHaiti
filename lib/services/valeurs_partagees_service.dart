import 'package:supabase_flutter/supabase_flutter.dart';

import '../constants/categories.dart';
import '../constants/normaliser.dart';
import '../constants/zones.dart';

/// Zones, catégories et sous-catégories ajoutées par les vendeurs
/// Path : lib/services/valeurs_partagees_service.dart
/// Tables Supabase : valeurs_ajoutees + fonction valeurs_proposees()
///   (supabase/migration_valeurs_partagees.sql)
///
/// Quand un vendeur écrit une zone, une catégorie ou une sous-catégorie
/// qui n'est pas dans la liste de l'app, elle est enregistrée ici à
/// l'enregistrement de sa boutique. Les autres vendeurs la retrouvent
/// ensuite dans leurs menus déroulants.
///
/// Tant que la migration n'est pas exécutée sur Supabase, les appels
/// échouent sans bruit : les menus montrent seulement les listes de
/// l'app et la boutique s'enregistre normalement.
class ValeursPartageesService {
  ValeursPartageesService._();

  /// Nombre de vendeurs différents qui doivent avoir ajouté une valeur
  /// avant qu'elle soit proposée aux autres (1 = tout de suite).
  static const int seuilVendeurs = 1;

  static ValeursPartagees? _cache;

  /// Valeurs proposées par les autres vendeurs (gardées en mémoire ;
  /// `rafraichir: true` relit Supabase).
  static Future<ValeursPartagees> charger({bool rafraichir = false}) async {
    if (_cache != null && !rafraichir) return _cache!;
    try {
      final rows = await Supabase.instance.client.rpc(
          'valeurs_proposees',
          params: {'p_min_vendeurs': seuilVendeurs}) as List<dynamic>;
      final zones = <String>[];
      final categories = <String>[];
      final sous = <String, List<String>>{};
      for (final r in rows.cast<Map<String, dynamic>>()) {
        final valeur = (r['valeur'] ?? '').toString();
        switch (r['type']) {
          case 'zone':
            zones.add(valeur);
          case 'categorie':
            categories.add(valeur);
          case 'sous_categorie':
            (sous[(r['parent'] ?? '').toString()] ??= []).add(valeur);
        }
      }
      _cache = ValeursPartagees(
          zones: zones, categories: categories, sousCategories: sous);
    } catch (_) {
      _cache = const ValeursPartagees();
    }
    return _cache!;
  }

  /// Enregistre les valeurs de la boutique qui ne sont pas dans les
  /// listes de l'app. Une valeur déjà ajoutée par ce vendeur est ignorée.
  /// Ne lève jamais d'erreur : la boutique est déjà enregistrée.
  static Future<void> enregistrer({
    required List<String> zones,
    required List<String> categories,
    required Map<String, List<String>> sousCategories,
  }) async {
    bool officielle(String v, List<String> liste) =>
        liste.any((o) => Normaliser.meme(o, v));
    final lignes = <Map<String, dynamic>>[
      for (final z in zones)
        if (!officielle(z, Zones.toutes))
          {'type': 'zone', 'parent': '', 'valeur': z},
      for (final c in categories)
        if (!officielle(c, Categories.toutes))
          {'type': 'categorie', 'parent': '', 'valeur': c},
      for (final e in sousCategories.entries)
        for (final s in e.value)
          if (!officielle(s, Categories.de(e.key)))
            {'type': 'sous_categorie', 'parent': e.key, 'valeur': s},
    ];
    if (lignes.isEmpty) return;
    try {
      await Supabase.instance.client.from('valeurs_ajoutees').upsert(lignes,
          onConflict: 'type,cle_parent,cle,vendeur_id',
          ignoreDuplicates: true);
      _cache = null;
    } catch (_) {}
  }
}

/// Valeurs ajoutées par les vendeurs, prêtes pour les menus déroulants.
class ValeursPartagees {
  final List<String> zones;
  final List<String> categories;
  /// Catégorie → sous-catégories ajoutées par les vendeurs.
  final Map<String, List<String>> sousCategories;

  const ValeursPartagees({
    this.zones = const [],
    this.categories = const [],
    this.sousCategories = const {},
  });

  /// Toutes les zones du menu : celles de l'app puis celles des vendeurs.
  List<String> get toutesZones => Normaliser.fusionner(Zones.toutes, zones);

  /// Toutes les catégories du menu.
  List<String> get toutesCategories =>
      Normaliser.fusionner(Categories.toutes, categories);

  /// Sous-catégories d'une catégorie : celles de l'app puis celles des
  /// vendeurs (catégorie comparée sans accents ni majuscules).
  List<String> sousCategoriesDe(String categorie) {
    final ajoutees = <String>[];
    for (final e in sousCategories.entries) {
      if (Normaliser.meme(e.key, categorie)) ajoutees.addAll(e.value);
    }
    return Normaliser.fusionner(Categories.de(categorie), ajoutees);
  }
}
