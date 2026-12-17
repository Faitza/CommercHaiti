import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../l10n/traduction.dart';
import '../services/valeurs_partagees_service.dart';
import 'choix_avec_ajout.dart';

/// Choix des catégories et sous-catégories vendues
/// Path : lib/widgets/categories_boutique_widget.dart
///
/// 1. Catégories : menu déroulant (celles de l'app, Categories.toutes,
///    puis celles que d'autres vendeurs ont ajoutées) + champ pour en
///    écrire une autre.
/// 2. Pour chaque catégorie choisie : même chose pour ses
///    sous-catégories (optionnel).
/// Utilisé à la création de la boutique (create_shop_screen.dart) et
/// dans sa modification (vendor_edit_shop_screen.dart). Les choix
/// appartiennent à l'écran parent, prévenu via `onChanged` et
/// `onSousCategoriesChanged`.
class CategoriesBoutiqueWidget extends StatefulWidget {
  final List<String> selection;
  final ValueChanged<List<String>> onChanged;
  /// Catégorie → sous-catégories choisies (colonne shops.sous_categories).
  final Map<String, List<String>> sousCategories;
  final ValueChanged<Map<String, List<String>>> onSousCategoriesChanged;
  final bool isDark;

  const CategoriesBoutiqueWidget({
    super.key,
    required this.selection,
    required this.onChanged,
    required this.sousCategories,
    required this.onSousCategoriesChanged,
    required this.isDark,
  });

  @override
  State<CategoriesBoutiqueWidget> createState() =>
      _CategoriesBoutiqueWidgetState();
}

class _CategoriesBoutiqueWidgetState extends State<CategoriesBoutiqueWidget> {
  ValeursPartagees _partagees = const ValeursPartagees();

  @override
  void initState() {
    super.initState();
    ValeursPartageesService.charger().then((v) {
      if (mounted) setState(() => _partagees = v);
    });
  }

  void _categoriesChangees(List<String> l) {
    widget.onChanged(l);
    // Une catégorie retirée emporte ses sous-catégories.
    final restantes = Map<String, List<String>>.from(widget.sousCategories)
      ..removeWhere((cat, _) => !l.contains(cat));
    if (restantes.length != widget.sousCategories.length) {
      widget.onSousCategoriesChanged(restantes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChoixAvecAjout(
          options: _partagees.toutesCategories,
          selection: widget.selection,
          onChanged: _categoriesChangees,
          isDark: isDark,
          libelleMenu: 'Choisir une catégorie',
          libelleAutre: 'Autre catégorie (si elle n\'est pas dans la liste)',
          messageDeja: 'Cette catégorie est déjà dans la liste',
        ),
        for (final cat in widget.selection)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface(isDark),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderColor(isDark)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    context.tr('Sous-catégories : {categorie}',
                        {'categorie': context.tr(cat)}),
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimaryFor(isDark))),
                const SizedBox(height: 8),
                ChoixAvecAjout(
                  options: _partagees.sousCategoriesDe(cat),
                  selection: widget.sousCategories[cat] ?? const [],
                  onChanged: (l) => widget.onSousCategoriesChanged({
                    ...widget.sousCategories,
                    cat: l,
                  }..removeWhere((_, v) => v.isEmpty)),
                  isDark: isDark,
                  libelleMenu: 'Choisir une sous-catégorie',
                  libelleAutre:
                      'Autre sous-catégorie (si elle n\'est pas dans la liste)',
                  messageDeja: 'Cette sous-catégorie est déjà dans la liste',
                ),
              ],
            ),
          ),
      ],
    );
  }
}

