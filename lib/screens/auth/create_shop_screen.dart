import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../providers/auth_provider.dart';
import '../../providers/theme_provider.dart';
import '../../constants/app_colors.dart';
import '../../l10n/traduction.dart';
import '../../services/database_service.dart';
import '../../services/storage_service.dart';
import '../../models/shop_model.dart';
import '../../services/valeurs_partagees_service.dart';
import '../../widgets/categories_boutique_widget.dart';
import '../../widgets/horaire_boutique_widget.dart';
import '../../widgets/zones_livraison_selecteur.dart';
import 'package:cached_network_image/cached_network_image.dart';

/// Créer boutique — Faitza COLAS
/// Branch : feature/auth-roles
/// Path : lib/screens/auth/create_shop_screen.dart
/// Premier écran après inscription vendeur
// Formulaire de finalisation de la boutique : le vendeur vient de créer
// son compte (voir auth_screen.dart) et doit maintenant renseigner les
// informations de sa boutique (nom, description, logo, zones de
// livraison) avant d'accéder à son tableau de bord.
class CreateShopScreen extends StatefulWidget {
  // Code boutique déjà attribué (anciens comptes, users.shop_code). Vide
  // pour un nouveau vendeur : le code est alors généré ici à partir du
  // nom de la boutique, saisi une seule fois sur cet écran.
  final String shopCode;
  const CreateShopScreen({super.key, this.shopCode = ''});

  @override
  State<CreateShopScreen> createState() => _CreateShopScreenState();
}

class _CreateShopScreenState extends State<CreateShopScreen> {
  // Clé du formulaire, utilisée pour déclencher la validation de tous les
  // champs d'un coup (_formKey.currentState!.validate()).
  final _formKey = GlobalKey<FormState>();
  // Services d'accès aux données (Supabase) et au stockage (upload logo).
  final _db = DatabaseService();
  final _storage = StorageService();
  // Sélecteur d'image natif (galerie photo du téléphone).
  final _picker = ImagePicker();

  final _nomCtrl         = TextEditingController();
  final _descriptionCtrl = TextEditingController();

  // Code boutique affiché et enregistré (voir initState).
  String _code = '';

  @override
  void initState() {
    super.initState();
    _code = widget.shopCode;
    // Pas de code reçu : aperçu régénéré en direct à partir du nom saisi.
    if (widget.shopCode.isEmpty) {
      _nomCtrl.addListener(() {
        final nom = _nomCtrl.text.trim();
        setState(() => _code = nom.isEmpty
            ? ''
            : context.read<AuthProvider>().generateShopCode(nom));
      });
    }
  }

  // URL du logo une fois uploadé (null tant qu'aucun logo n'a été choisi).
  String? _logoUrl;
  // Zones de livraison sélectionnées par le vendeur (au moins une requise).
  final List<String> _zonesSelectionnees = [];
  // Catégories vendues choisies par le vendeur (au moins une requise).
  List<String> _categoriesSelectionnees = [];
  // Sous-catégories choisies, par catégorie (optionnel).
  Map<String, List<String>> _sousCategories = {};
  // Horaire : pré-rempli 08:00 → 18:00, Lundi → Samedi, modifiable.
  TimeOfDay? _ouverture = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay? _fermeture = const TimeOfDay(hour: 18, minute: 0);
  List<String> _jours = List<String>.from(ShopModel.joursSemaine);
  // Indique un chargement en cours (upload logo ou création boutique) —
  // désactive le bouton de soumission et affiche un spinner.
  bool _isLoading = false;

  // Mode sombre courant, mis à jour à chaque build() et réutilisé par les
  // méthodes utilitaires (_label, _deco) qui construisent des widgets en
  // dehors de build() lui-même.
  bool _isDark = false;

  // Ouvre la galerie photo, puis envoie l'image choisie vers le service
  // de stockage (Supabase Storage) associée à l'ID de l'utilisateur
  // courant. Met à jour `_logoUrl` avec l'URL retournée.
  Future<void> _uploadLogo() async {
    // Checklist production (point 09) : bloque un 2e appui pendant que le
    // premier est en cours (le bouton grisé ne suffit pas : deux appuis
    // très rapides passent avant que l'écran se redessine).
    if (_isLoading) return;
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      // Checklist production (point 14) : réduit déjà la photo au moment
      // du choix (moins de mémoire, compression plus rapide ensuite).
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    // Si l'utilisateur annule la sélection, `file` est null : on arrête là.
    if (file == null) return;

    setState(() => _isLoading = true);
    final auth = context.read<AuthProvider>();
    final url = await _storage.uploadShopLogo(
      file: file,
      shopId: auth.currentUser!.id,
    );
    if (!mounted) return;
    setState(() {
      // Checklist production (point 15) : on garde l'ancien logo si
      // l'envoi a échoué, et on dit pourquoi.
      if (url != null) _logoUrl = url;
      _isLoading = false;
    });
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_storage.derniereErreur ??
            traduire('Échec du téléversement du logo — réessayez')),
        backgroundColor: const Color(0xFFE63946),
      ));
    }
  }

  // Valide le formulaire, s'assure qu'au moins une zone de livraison est
  // sélectionnée, puis construit un ShopModel et l'enregistre en base via
  // DatabaseService.createShop. Une fois la boutique créée, rafraîchit
  // l'ID de boutique stocké dans AuthProvider (nécessaire pour que le
  // reste de l'app — dashboard, produits, etc. — sache à quelle boutique
  // le vendeur est rattaché) puis navigue vers le tableau de bord vendeur.
  Future<void> _creerBoutique() async {
    // Checklist production (point 09) : bloque un 2e appui pendant que le
    // premier est en cours (le bouton grisé ne suffit pas : deux appuis
    // très rapides passent avant que l'écran se redessine).
    if (_isLoading) return;
    if (!_formKey.currentState!.validate()) return;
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

    setState(() => _isLoading = true);
    final auth = context.read<AuthProvider>();

    // Construction du modèle boutique. `id` est laissé vide car il sera
    // généré côté base de données (ex: uuid) lors de l'insertion.
    final shop = ShopModel(
      id: '',
      proprietaireId: auth.currentUser!.id,
      nom: _nomCtrl.text.trim(),
      description: _descriptionCtrl.text.trim(),
      logoUrl: _logoUrl,
      shopCode: _code.isNotEmpty
          ? _code
          : auth.generateShopCode(_nomCtrl.text.trim()),
      // Convertit chaque zone sélectionnée en objet ZoneLivraison avec
      // des délais de livraison par défaut (20 à 45 minutes).
      zonesLivraison: _zonesSelectionnees.map((z) =>
          ZoneLivraison(zone: z, delaiMin: 20, delaiMax: 45)).toList(),
      categories: _categoriesSelectionnees,
      sousCategories: _sousCategories,
      horaireOuverture: HoraireBoutiqueWidget.versTexte(_ouverture),
      horaireFermeture: HoraireBoutiqueWidget.versTexte(_fermeture),
      joursOuverture: _jours,
      createdAt: DateTime.now(),
    );

    try {
      await _db.createShop(shop);
      // Les zones / catégories / sous-catégories écrites à la main sont
      // proposées ensuite aux autres vendeurs. Non bloquant.
      await ValeursPartageesService.enregistrer(
        zones: _zonesSelectionnees,
        categories: _categoriesSelectionnees,
        sousCategories: _sousCategories,
      );
      // Nouveau vendeur : le code boutique est aussi gardé dans son profil
      // (users.shop_code). Non bloquant : la boutique est déjà créée.
      if (widget.shopCode.isEmpty) {
        try {
          await _db.updateUser(auth.currentUser!.id,
              {'shop_code': shop.shopCode});
        } catch (_) {}
      }
      // Recharge l'ID de boutique dans AuthProvider maintenant qu'une
      // boutique existe pour ce vendeur.
      await auth.refreshShopId();
      if (mounted) context.go('/vendor/dashboard');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(traduire('Erreur : {erreur}', {'erreur': e.toString()})),
          backgroundColor: const Color(0xFFE63946),
        ));
      }
    } finally {
      // Toujours exécuté (succès ou erreur) : on désactive le spinner.
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _isDark = context.watch<ThemeProvider>().isDarkMode;
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg(_isDark),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D2B5E),
        foregroundColor: Colors.white,
        title: Text(context.tr('Créer ma boutique')),
        // Pas de bouton retour automatique : cet écran est une étape
        // obligatoire après inscription vendeur, l'utilisateur ne doit
        // pas pouvoir revenir en arrière avant de l'avoir complétée.
        automaticallyImplyLeading: false,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Code boutique
              // Encadré affichant le code boutique généré automatiquement
              // (en lecture seule) — sert à identifier la boutique sur les
              // reçus/commandes.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF3FB),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(children: [
                  Text(context.tr('Votre code boutique'),
                      style: const TextStyle(color: Color(0xFF666666))),
                  const SizedBox(height: 4),
                  Text(_code.isEmpty
                          ? context.tr('Tapez le nom de la boutique')
                          : _code,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: _code.isEmpty ? 14 : 22,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF0D2B5E),
                          letterSpacing: _code.isEmpty ? 0 : 2)),
                  const SizedBox(height: 4),
                  Text(context.tr('Ce code identifie votre boutique sur les reçus'),
                      style: const TextStyle(fontSize: 11, color: Color(0xFF666666)),
                      textAlign: TextAlign.center),
                ]),
              ),
              const SizedBox(height: 24),

              // Logo
              // Zone circulaire cliquable pour choisir/afficher le logo de
              // la boutique. Affiche une icône "ajouter photo" tant
              // qu'aucun logo n'est choisi, sinon l'image elle-même en
              // fond (DecorationImage).
              Center(
                child: GestureDetector(
                  onTap: _uploadLogo,
                  child: Container(
                    width: 100, height: 100,
                    decoration: BoxDecoration(
                      color: AppColors.surface(_isDark),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.borderColor(_isDark), width: 2),
                      image: _logoUrl != null
                          ? DecorationImage(
                              image: CachedNetworkImageProvider(_logoUrl!),
                              fit: BoxFit.cover)
                          : null,
                    ),
                    child: _logoUrl == null
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_a_photo_outlined,
                                  color: AppColors.accentFor(_isDark), size: 28),
                              const SizedBox(height: 4),
                              Text(context.tr('Logo'), style: TextStyle(
                                  fontSize: 12, color: AppColors.textSecondaryFor(_isDark))),
                            ])
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Précise que le logo est facultatif (des initiales seront
              // affichées par défaut ailleurs dans l'app si absent).
              Center(
                child: Text(context.tr('Optionnel — initiales affichées si absent'),
                    style: TextStyle(fontSize: 11, color: AppColors.textSecondaryFor(_isDark))),
              ),
              const SizedBox(height: 24),

              // Nom
              // Champ obligatoire : nom de la boutique (3 à 50 caractères).
              _label('Nom de la boutique *'),
              TextFormField(
                controller: _nomCtrl,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return traduire('Nom requis');
                  final t = v.trim();
                  if (t.length < 3) return traduire('Minimum 3 caractères');
                  if (t.length > 50) return traduire('Maximum 50 caractères');
                  if (!RegExp(r"^[A-Za-zÀ-ÿ' \-0-9&]+$").hasMatch(t)) {
                    return traduire('Caractères non autorisés');
                  }
                  if (!RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(t)) {
                    return traduire('Le nom ne peut pas être uniquement des chiffres');
                  }
                  if (t.replaceAll(RegExp(r'[^0-9]'), '').length > 4) {
                    return traduire('Maximum 4 chiffres dans le nom');
                  }
                  return null;
                },
                decoration: _deco('Marché Frais Lakay'),
              ),
              const SizedBox(height: 16),

              // Description
              // Champ obligatoire : description de la boutique (10 à 200
              // caractères), affiché sur plusieurs lignes.
              _label('Description *'),
              TextFormField(
                controller: _descriptionCtrl,
                maxLines: 3,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return traduire('Description requise');
                  final t = v.trim();
                  if (t.length < 10) return traduire('Minimum 10 caractères');
                  if (t.length > 200) return traduire('Maximum 200 caractères');
                  if (RegExp(r'\d').hasMatch(t)) {
                    return traduire('La description ne doit contenir aucun chiffre');
                  }
                  return null;
                },
                decoration: _deco('Décrivez votre boutique...'),
              ),
              const SizedBox(height: 24),

              // Zones livraison
              // Menu déroulant des zones de la liste + champ "Autre
              // zone" pour en écrire une qui n'y est pas.
              _label('Zones de livraison *'),
              Text(context.tr('Choisissez les zones où vous livrez'),
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondaryFor(_isDark))),
              const SizedBox(height: 12),
              ZonesLivraisonSelecteur(
                zones: _zonesSelectionnees,
                isDark: _isDark,
                onChanged: (l) => setState(() => _zonesSelectionnees
                  ..clear()
                  ..addAll(l)),
              ),
              const SizedBox(height: 24),

              // Catégories vendues + sous-catégories
              // Menus déroulants + champ "Autre" : limitent ensuite les
              // choix proposés à l'ajout d'un produit.
              _label('Catégories vendues *'),
              Text(context.tr('Choisissez les catégories de produits que vous vendez, puis leurs sous-catégories'),
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondaryFor(_isDark))),
              const SizedBox(height: 12),
              CategoriesBoutiqueWidget(
                selection: _categoriesSelectionnees,
                isDark: _isDark,
                onChanged: (l) => setState(() => _categoriesSelectionnees = l),
                sousCategories: _sousCategories,
                onSousCategoriesChanged: (m) =>
                    setState(() => _sousCategories = m),
              ),
              const SizedBox(height: 24),

              // Horaire
              // Heures (TimePicker) + jours de travail : la boutique
              // s'affiche ensuite ouverte / fermée automatiquement.
              _label('Horaire d\'ouverture *'),
              HoraireBoutiqueWidget(
                ouverture: _ouverture,
                fermeture: _fermeture,
                jours: _jours,
                isDark: _isDark,
                onOuvertureChanged: (t) => setState(() => _ouverture = t),
                onFermetureChanged: (t) => setState(() => _fermeture = t),
                onJoursChanged: (l) => setState(() => _jours = l),
              ),
              const SizedBox(height: 32),

              // Bouton
              // Bouton de soumission final : désactivé et affichant un
              // spinner pendant `_isLoading` (upload logo ou création en
              // cours), sinon déclenche `_creerBoutique`.
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D2B5E),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _isLoading ? null : _creerBoutique,
                  child: _isLoading
                      ? const SizedBox(width: 20, height: 20,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2))
                      : Text(context.tr('Créer ma boutique'),
                          style: const TextStyle(color: Colors.white,
                              fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  // Libellé au-dessus d'un champ de formulaire (même style que les autres
  // écrans d'authentification, pour cohérence visuelle).
  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(context.tr(t), style: TextStyle(fontSize: 14,
            fontWeight: FontWeight.w600, color: AppColors.textPrimaryFor(_isDark))),
      );

  // Décoration commune des champs de texte de cet écran (fond gris clair,
  // pas de bordure visible sauf en cas d'erreur).
  InputDecoration _deco(String hint) => InputDecoration(
        hintText: context.tr(hint),
        hintStyle: TextStyle(color: AppColors.textSecondaryFor(_isDark)),
        filled: true,
        fillColor: AppColors.inputFill(_isDark),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none),
        errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFE63946))),
        contentPadding: const EdgeInsets.symmetric(
            horizontal: 16, vertical: 14),
      );

  @override
  void dispose() {
    // Libère les contrôleurs de texte pour éviter les fuites mémoire.
    _nomCtrl.dispose();
    _descriptionCtrl.dispose();
    super.dispose();
  }
}
