import 'package:flutter/material.dart';
import '../../l10n/traduction.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import '../../providers/auth_provider.dart';
import '../../services/database_service.dart';
import '../../services/storage_service.dart';
import '../../models/shop_model.dart';
import '../../providers/theme_provider.dart';
import '../../constants/app_colors.dart';
import '../../services/valeurs_partagees_service.dart';
import '../../widgets/categories_boutique_widget.dart';
import '../../widgets/horaire_boutique_widget.dart';
import '../../widgets/zones_livraison_selecteur.dart';
import 'package:cached_network_image/cached_network_image.dart';

/// Modifier infos boutique — vendeur (menu Paramètres)
/// Path : lib/screens/vendor/vendor_edit_shop_screen.dart
///
/// Formulaire permettant au vendeur de modifier les informations de sa
/// boutique : nom, description, logo, statut ouvert/fermé et zones de
/// livraison desservies. Accessible depuis le menu Paramètres.
class VendorEditShopScreen extends StatefulWidget {
  const VendorEditShopScreen({super.key});

  @override
  State<VendorEditShopScreen> createState() => _VendorEditShopScreenState();
}

class _VendorEditShopScreenState extends State<VendorEditShopScreen> {
  // Clé du formulaire, utilisée pour déclencher la validation de tous les
  // champs (`_formKey.currentState!.validate()`).
  final _formKey = GlobalKey<FormState>();
  // Service d'accès aux données Supabase pour la boutique (getShop,
  // updateShop).
  final _db = DatabaseService();
  // Service d'upload de fichiers vers Supabase Storage (logo).
  final _storage = StorageService();
  // Sélecteur d'image de la galerie du téléphone/ordinateur.
  final _picker = ImagePicker();

  final _nomCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  // Numéro MonCash où les clients envoient leur paiement (optionnel).
  final _moncashCtrl = TextEditingController();

  // Modèle de la boutique chargé depuis Supabase, conservé pour connaître
  // son id (`_shop!.id`) et son `proprietaireId` lors des mises à jour.
  ShopModel? _shop;
  // URL du logo actuellement affiché (peut être mise à jour après upload).
  String? _logoUrl;
  // Zones de livraison actuellement cochées par le vendeur.
  final List<String> _zonesSelectionnees = [];
  // Prix de livraison saisi pour chaque zone sélectionnée (en HTG).
  final Map<String, TextEditingController> _fraisCtrls = {};

  TextEditingController _fraisCtrl(String zone) =>
      _fraisCtrls.putIfAbsent(zone, () => TextEditingController());
  // Catégories vendues choisies par le vendeur.
  List<String> _categoriesSelectionnees = [];
  // Sous-catégories choisies, par catégorie (optionnel).
  Map<String, List<String>> _sousCategories = {};
  // Horaire (heures + jours de travail), enregistré avec le formulaire.
  TimeOfDay? _ouverture;
  TimeOfDay? _fermeture;
  List<String> _jours = [];
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    // Chargement des données actuelles de la boutique dès l'ouverture,
    // pour pré-remplir le formulaire.
    _charger();
  }

  /// Charge la boutique du vendeur connecté et pré-remplit tous les
  /// champs du formulaire avec ses valeurs actuelles.
  Future<void> _charger() async {
    // IMPORTANT : `AuthProvider.shopId` est l'UUID réel (table `shops`,
    // résolu via `shops.proprietaire_id`) — c'est cet id qui identifie la
    // boutique en base, contrairement au `shopCode` qui n'est qu'un code
    // d'affichage lisible par l'utilisateur.
    final shopId = context.read<AuthProvider>().shopId;
    if (shopId == null) {
      setState(() => _isLoading = false);
      return;
    }
    try {
      // Récupère la ligne `shops` correspondante et la convertit en
      // ShopModel.
      final row = await _db.getShop(shopId);
      if (row == null) {
        setState(() => _isLoading = false);
        return;
      }
      setState(() {
        _shop = row;
        _nomCtrl.text = row.nom;
        _descriptionCtrl.text = row.description;
        _moncashCtrl.text = row.moncashNumero ?? '';
        _logoUrl = row.logoUrl;
        _ouverture = HoraireBoutiqueWidget.depuisTexte(row.horaireOuverture);
        _fermeture = HoraireBoutiqueWidget.depuisTexte(row.horaireFermeture);
        _jours = List<String>.from(row.joursOuverture);
        // Reconstruit la liste des zones sélectionnées à partir des
        // objets `zonesLivraison` de la boutique (on ne garde que le nom
        // de la zone, pas les délais).
        _zonesSelectionnees
          ..clear()
          ..addAll(row.zonesLivraison.map((z) => z.zone));
        for (final z in row.zonesLivraison) {
          _fraisCtrl(z.zone).text =
              z.frais > 0 ? z.frais.toStringAsFixed(0) : '';
        }
        _categoriesSelectionnees = List<String>.from(row.categories);
        _sousCategories = Map<String, List<String>>.from(row.sousCategories);
        _isLoading = false;
      });
    } catch (_) {
      setState(() => _isLoading = false);
    }
  }

  /// Recharge uniquement la boutique après un forçage ouvert/fermé, sans
  /// toucher aux champs du formulaire en cours de modification.
  Future<void> _rechargerStatut() async {
    if (_shop == null) return;
    final shop = await _db.getShop(_shop!.id);
    if (mounted && shop != null) setState(() => _shop = shop);
  }

  /// Ouvre la galerie pour choisir une nouvelle photo de logo, l'envoie
  /// vers Supabase Storage via StorageService, puis met à jour l'aperçu
  /// local avec l'URL retournée. Noter que l'upload en base de données
  /// (colonne `logo_url`) ne se fait qu'au moment d'"Enregistrer" — cette
  /// méthode ne fait qu'uploader le fichier et mémoriser son URL.
  Future<void> _uploadLogo() async {
    // Checklist production (point 09) : bloque un 2e appui pendant que le
    // premier est en cours (le bouton grisé ne suffit pas : deux appuis
    // très rapides passent avant que l'écran se redessine).
    if (_isSaving) return;
    if (_shop == null) return;
    // `pickImage` retourne un `XFile` (type multiplateforme de
    // image_picker) et non un `dart:io.File`, car dart:io n'existe pas
    // sur Flutter Web — cette app doit fonctionner en web comme en mobile.
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      // Checklist production (point 14) : réduit déjà la photo au moment
      // du choix (moins de mémoire, compression plus rapide ensuite).
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (file == null) return;
    setState(() => _isSaving = true);
    // `StorageService.uploadShopLogo` lit le fichier en `Uint8List`
    // (bytes bruts, compatibles web et mobile) plutôt que de le manipuler
    // via `dart:io.File`, puis l'envoie dans le bucket Supabase Storage
    // dédié aux logos de boutique, et retourne l'URL publique du fichier
    // uploadé.
    final url = await _storage.uploadShopLogo(
      file: file,
      shopId: _shop!.proprietaireId,
    );
    if (!mounted) return;
    setState(() {
      // Checklist production (point 15) : on garde l'ancien logo si
      // l'envoi a échoué, et on dit pourquoi.
      if (url != null) _logoUrl = url;
      _isSaving = false;
    });
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_storage.derniereErreur ??
            traduire('Échec du téléversement du logo — réessayez')),
        backgroundColor: const Color(0xFFE63946),
      ));
    }
  }

  /// Valide le formulaire puis enregistre les modifications de la
  /// boutique en base via un UPDATE Supabase sur la table `shops`.
  Future<void> _enregistrer() async {
    // Checklist production (point 09) : bloque un 2e appui pendant que le
    // premier est en cours (le bouton grisé ne suffit pas : deux appuis
    // très rapides passent avant que l'écran se redessine).
    if (_isSaving) return;
    if (!_formKey.currentState!.validate() || _shop == null) return;
    // Règle métier : au moins une zone de livraison doit être
    // sélectionnée, sinon la boutique ne pourrait livrer nulle part.
    if (_zonesSelectionnees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(traduire('Sélectionnez au moins une zone de livraison')),
        backgroundColor: const Color(0xFFE63946),
      ));
      return;
    }
    if (_categoriesSelectionnees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(traduire('Sélectionnez au moins une catégorie vendue')),
        backgroundColor: const Color(0xFFE63946),
      ));
      return;
    }
    if (_ouverture == null || _fermeture == null ||
        _ouverture == _fermeture || _jours.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(traduire('Horaire incomplet : heures d\'ouverture et de '
            'fermeture différentes, et au moins un jour de travail')),
        backgroundColor: const Color(0xFFE63946),
      ));
      return;
    }
    setState(() => _isSaving = true);
    try {
      // Met à jour la ligne `shops` correspondant à `_shop!.id` avec les
      // nouvelles valeurs saisies. Les zones de livraison sont
      // reconstruites en objets {zone, delai_min, delai_max} — les délais
      // sont ici fixés à des valeurs par défaut (20-45 min) car ce
      // formulaire ne permet pas encore de les personnaliser par zone.
      final moncash = _moncashCtrl.text.trim();
      await _db.updateShop(_shop!.id, {
        // Envoyé seulement s'il a changé : ce formulaire continue de
        // marcher tant que migration_moncash.sql n'a pas été exécutée.
        if (moncash != (_shop!.moncashNumero ?? ''))
          'moncash_numero': moncash.isEmpty ? null : moncash,
        'nom': _nomCtrl.text.trim(),
        'description': _descriptionCtrl.text.trim(),
        'logo_url': _logoUrl,
        'horaire_ouverture': HoraireBoutiqueWidget.versTexte(_ouverture),
        'horaire_fermeture': HoraireBoutiqueWidget.versTexte(_fermeture),
        'jours_ouverture': _jours,
        // Chaque zone garde ses délais existants (20-45 min par défaut)
        // et reçoit le prix de livraison saisi (vide = gratuit).
        'zones_livraison': _zonesSelectionnees.map((z) {
          ZoneLivraison? existante;
          for (final e in _shop!.zonesLivraison) {
            if (e.zone == z) existante = e;
          }
          final frais = double.tryParse(
                  _fraisCtrl(z).text.trim().replaceAll(',', '.')) ??
              0;
          return {
            'zone': z,
            'delai_min': existante?.delaiMin ?? 20,
            'delai_max': existante?.delaiMax ?? 45,
            'frais': frais < 0 ? 0 : frais,
          };
        }).toList(),
        'categories': _categoriesSelectionnees,
        // Envoyé seulement s'il a changé : ce formulaire continue de
        // marcher tant que migration_valeurs_partagees.sql n'a pas été
        // exécutée.
        if (!_memesSousCategories(_sousCategories, _shop!.sousCategories))
          'sous_categories': _sousCategories,
      });
      // Les zones / catégories / sous-catégories écrites à la main sont
      // proposées ensuite aux autres vendeurs. Non bloquant.
      await ValeursPartageesService.enregistrer(
        zones: _zonesSelectionnees,
        categories: _categoriesSelectionnees,
        sousCategories: _sousCategories,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(traduire('Erreur : {erreur}', {'erreur': e.toString()})),
          backgroundColor: const Color(0xFFE63946),
        ));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  static bool _memesSousCategories(
      Map<String, List<String>> a, Map<String, List<String>> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      final autre = b[e.key];
      if (autre == null || autre.join('\u0000') != e.value.join('\u0000')) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.watch<ThemeProvider>().isDarkMode;
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg(isDark),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D2B5E),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(context.tr('Infos boutique')),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _shop == null
              ? Center(child: Text(context.tr('Boutique introuvable')))
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Bandeau d'info affichant le code boutique
                        // (`shopCode`, ex : "MFL-2026-4892") — c'est un
                        // identifiant purement lisible/affiché à
                        // l'utilisateur, en lecture seule ici. Il ne sert
                        // jamais de clé pour les requêtes Supabase (voir
                        // note plus haut sur `AuthProvider.shopId`).
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF3FB),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(children: [
                            Text(context.tr('Code boutique'),
                                style: TextStyle(color: AppColors.textSecondaryFor(isDark))),
                            const SizedBox(height: 4),
                            Text(_shop!.shopCode,
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0D2B5E),
                                    letterSpacing: 2)),
                          ]),
                        ),
                        const SizedBox(height: 24),
                        // Avatar circulaire du logo — tap pour ouvrir la
                        // galerie et changer le logo via `_uploadLogo`.
                        // Affiche l'image réseau si un logo existe déjà,
                        // sinon une icône "ajouter une photo".
                        Center(
                          child: GestureDetector(
                            onTap: _uploadLogo,
                            child: Container(
                              width: 100, height: 100,
                              decoration: BoxDecoration(
                                color: AppColors.inputFill(isDark),
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: AppColors.borderColor(isDark), width: 2),
                                image: _logoUrl != null
                                    ? DecorationImage(
                                        image: CachedNetworkImageProvider(_logoUrl!),
                                        fit: BoxFit.cover)
                                    : null,
                              ),
                              child: _logoUrl == null
                                  ? Icon(Icons.add_a_photo_outlined,
                                      color: AppColors.accentFor(isDark), size: 28)
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        // Champ nom de la boutique — obligatoire.
                        Text(context.tr('Nom de la boutique *'),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _nomCtrl,
                          validator: (v) =>
                              v == null || v.isEmpty ? traduire('Nom requis') : null,
                        ),
                        const SizedBox(height: 16),
                        // Champ description de la boutique — obligatoire,
                        // multi-lignes (3 lignes visibles).
                        Text(context.tr('Description *'),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _descriptionCtrl,
                          maxLines: 3,
                          validator: (v) => v == null || v.isEmpty
                              ? traduire('Description requise')
                              : null,
                        ),
                        const SizedBox(height: 16),
                        // Numéro MonCash (optionnel) : s'il est rempli, les
                        // clients peuvent choisir de payer par MonCash.
                        Text(context.tr('Numéro MonCash (optionnel)'),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _moncashCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            hintText: context.tr('Ex : 3712 3456'),
                            helperText:
                                context.tr('Les clients pourront payer par MonCash à ce numéro'),
                          ),
                          validator: (v) {
                            final chiffres =
                                (v ?? '').replaceAll(RegExp(r'[^\d]'), '');
                            if (chiffres.isEmpty) return null;
                            if (chiffres.length == 8 ||
                                (chiffres.length == 11 &&
                                    chiffres.startsWith('509'))) {
                              return null;
                            }
                            return traduire('Numéro invalide (8 chiffres)');
                          },
                        ),
                        const SizedBox(height: 16),
                        // Statut actuel + "Ouvrir maintenant" / "Fermer
                        // maintenant" (écrit immédiatement en base).
                        Text(context.tr('Statut'),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        ForcerStatutWidget(
                          shop: _shop!,
                          isDark: isDark,
                          onChanged: _rechargerStatut,
                        ),
                        const SizedBox(height: 16),
                        // Horaire automatique (enregistré avec le bouton
                        // "Enregistrer").
                        Text(context.tr('Horaire d\'ouverture *'),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        HoraireBoutiqueWidget(
                          ouverture: _ouverture,
                          fermeture: _fermeture,
                          jours: _jours,
                          isDark: isDark,
                          onOuvertureChanged: (t) =>
                              setState(() => _ouverture = t),
                          onFermetureChanged: (t) =>
                              setState(() => _fermeture = t),
                          onJoursChanged: (l) => setState(() => _jours = l),
                        ),
                        const SizedBox(height: 16),
                        // Zones de livraison : menu déroulant (zones de
                        // l'app + zones ajoutées par d'autres vendeurs) +
                        // champ "Autre zone" à écrire.
                        Text(context.tr('Zones de livraison *'),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        ZonesLivraisonSelecteur(
                          zones: _zonesSelectionnees,
                          isDark: isDark,
                          onChanged: (l) => setState(() => _zonesSelectionnees
                            ..clear()
                            ..addAll(l)),
                        ),
                        // Prix de livraison de chaque zone choisie : il
                        // s'ajoute au total de la commande du client.
                        if (_zonesSelectionnees.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(context.tr('Prix de livraison par zone (HTG)'),
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(context.tr('Laissez vide si la livraison est gratuite.'),
                              style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          for (final zone in _zonesSelectionnees)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Row(children: [
                                Expanded(child: Text(context.tr(zone))),
                                SizedBox(
                                  width: 110,
                                  child: TextFormField(
                                    controller: _fraisCtrl(zone),
                                    keyboardType: TextInputType.number,
                                    textAlign: TextAlign.right,
                                    decoration: const InputDecoration(
                                        hintText: '0', suffixText: 'HTG',
                                        isDense: true),
                                    validator: (v) {
                                      final t = (v ?? '').trim();
                                      if (t.isEmpty) return null;
                                      final n = double.tryParse(
                                          t.replaceAll(',', '.'));
                                      return n == null || n < 0
                                          ? traduire('Invalide')
                                          : null;
                                    },
                                  ),
                                ),
                              ]),
                            ),
                        ],
                        const SizedBox(height: 16),
                        // Catégories vendues + sous-catégories (menus
                        // déroulants + champ "Autre") : limitent les choix
                        // proposés à l'ajout d'un produit.
                        Text(context.tr('Catégories vendues *'),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        CategoriesBoutiqueWidget(
                          selection: _categoriesSelectionnees,
                          isDark: isDark,
                          onChanged: (l) =>
                              setState(() => _categoriesSelectionnees = l),
                          sousCategories: _sousCategories,
                          onSousCategoriesChanged: (m) =>
                              setState(() => _sousCategories = m),
                        ),
                        const SizedBox(height: 32),
                        // Bouton "Enregistrer" — désactivé pendant la
                        // sauvegarde (`_isSaving`) et remplacé par un
                        // indicateur de chargement.
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0D2B5E),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: _isSaving ? null : _enregistrer,
                            child: _isSaving
                                ? const SizedBox(width: 20, height: 20,
                                    child: CircularProgressIndicator(
                                        color: Colors.white, strokeWidth: 2))
                                : Text(context.tr('Enregistrer'),
                                    style: const TextStyle(color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
    );
  }

  @override
  void dispose() {
    _nomCtrl.dispose();
    _descriptionCtrl.dispose();
    _moncashCtrl.dispose();
    for (final c in _fraisCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }
}
