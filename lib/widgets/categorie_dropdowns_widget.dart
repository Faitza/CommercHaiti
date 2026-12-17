import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../l10n/traduction.dart';
import '../services/valeurs_partagees_service.dart';

/// Dropdowns catégorie + sous-catégorie — Faitza COLAS
/// Branch : feature/categories
/// Path : lib/widgets/categorie_dropdowns_widget.dart
///
/// Deux listes déroulantes côte à côte, utilisées dans les formulaires
/// d'ajout et de modification de produit :
///  - Catégorie : limitée aux catégories choisies par la boutique
///    (`categoriesAutorisees`).
///  - Sous-catégorie : change selon la catégorie sélectionnée. Ce sont
///    les sous-catégories choisies par la boutique pour cette catégorie
///    (`sousCategoriesBoutique`) ; si elle n'en a choisi aucune, celles
///    de l'app (Categories.sousCategories) et des autres vendeurs. Elle
///    est remise à zéro quand la catégorie change.
/// L'état (valeurs sélectionnées) est tenu par l'écran parent.
class CategorieDropdownsWidget extends StatefulWidget {
  final List<String> categoriesAutorisees;
  /// Catégorie → sous-catégories choisies par la boutique
  /// (shops.sous_categories).
  final Map<String, List<String>> sousCategoriesBoutique;
  final String? categorie;
  final String? sousCategorie;
  final ValueChanged<String?> onCategorieChanged;
  final ValueChanged<String?> onSousCategorieChanged;
  final bool isDark;

  const CategorieDropdownsWidget({
    super.key,
    required this.categoriesAutorisees,
    this.sousCategoriesBoutique = const {},
    required this.categorie,
    required this.sousCategorie,
    required this.onCategorieChanged,
    required this.onSousCategorieChanged,
    required this.isDark,
  });

  @override
  State<CategorieDropdownsWidget> createState() =>
      _CategorieDropdownsWidgetState();
}

class _CategorieDropdownsWidgetState extends State<CategorieDropdownsWidget> {
  ValeursPartagees _partagees = const ValeursPartagees();

  @override
  void initState() {
    super.initState();
    ValeursPartageesService.charger().then((v) {
      if (mounted) setState(() => _partagees = v);
    });
  }

  List<String> get categoriesAutorisees => widget.categoriesAutorisees;
  String? get categorie => widget.categorie;
  String? get sousCategorie => widget.sousCategorie;
  bool get isDark => widget.isDark;

  /// Sous-catégories proposées pour la catégorie choisie.
  List<String> _sousCategoriesDe(String? cat) {
    if (cat == null || cat.isEmpty) return const [];
    final choisies = widget.sousCategoriesBoutique[cat];
    if (choisies != null && choisies.isNotEmpty) return choisies;
    return _partagees.sousCategoriesDe(cat);
  }

  @override
  Widget build(BuildContext context) {
    // Un produit ancien peut avoir une valeur saisie en texte libre qui
    // n'est pas dans la liste : on l'ajoute aux choix pour qu'elle reste
    // affichée (sinon DropdownButtonFormField lève une erreur).
    final categories = [
      ...categoriesAutorisees,
      if (categorie != null &&
          categorie!.isNotEmpty &&
          !categoriesAutorisees.contains(categorie))
        categorie!,
    ];
    final sousCategoriesConnues = _sousCategoriesDe(categorie);
    final sousCategories = [
      ...sousCategoriesConnues,
      if (sousCategorie != null &&
          sousCategorie!.isNotEmpty &&
          !sousCategoriesConnues.contains(sousCategorie))
        sousCategorie!,
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _label(context.tr('Catégorie *')),
            DropdownButtonFormField<String>(
              // `key` dépendant de la valeur : force la reconstruction du
              // champ quand le parent change la valeur (chargement async).
              key: ValueKey('cat-$categorie'),
              initialValue: categorie?.isEmpty ?? true ? null : categorie,
              isExpanded: true,
              items: categories
                  .map((c) => DropdownMenuItem(value: c, child: Text(context.tr(c))))
                  .toList(),
              onChanged: widget.onCategorieChanged,
              validator: (v) => v == null || v.isEmpty ? traduire('Requis') : null,
              decoration: _deco(context.tr('Choisir')),
            ),
          ],
        )),
        const SizedBox(width: 12),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _label(context.tr('Sous-catégorie *')),
            DropdownButtonFormField<String>(
              // La clé inclut la catégorie : changer de catégorie recrée
              // ce champ avec la nouvelle liste de sous-catégories.
              key: ValueKey('sous-$categorie-$sousCategorie'
                  '-${sousCategories.length}'),
              initialValue:
                  sousCategorie?.isEmpty ?? true ? null : sousCategorie,
              isExpanded: true,
              items: sousCategories
                  .map((s) => DropdownMenuItem(value: s, child: Text(context.tr(s))))
                  .toList(),
              // Désactivé tant qu'aucune catégorie n'est choisie.
              onChanged: categorie == null || categorie!.isEmpty
                  ? null
                  : widget.onSousCategorieChanged,
              validator: (v) => v == null || v.isEmpty ? traduire('Requis') : null,
              decoration: _deco(categorie == null || categorie!.isEmpty
                  ? context.tr('Catégorie d\'abord')
                  : context.tr('Choisir')),
            ),
          ],
        )),
      ],
    );
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: TextStyle(fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimaryFor(isDark))),
      );

  InputDecoration _deco(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: AppColors.textSecondaryFor(isDark)),
        filled: true,
        fillColor: AppColors.inputFill(isDark),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(
            horizontal: 16, vertical: 14),
      );
}
