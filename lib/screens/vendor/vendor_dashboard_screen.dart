import 'package:flutter/material.dart';
import '../../l10n/traduction.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/order_provider.dart';
import '../../services/database_service.dart';
import '../../models/product_model.dart';
import '../../models/order_model.dart';
import '../../models/shop_model.dart';
import '../../widgets/shop_logo_widget.dart';
import '../../widgets/app_drawer_widget.dart';
import '../../providers/theme_provider.dart';
import '../../constants/app_colors.dart';
import '../../widgets/bottom_nav_item.dart';
import '../../services/recherche_photo_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'vendor_abonnement_screen.dart' show dateCourte;

/// Vendor Dashboard Screen — Faitza COLAS
/// Path : lib/screens/vendor/vendor_dashboard_screen.dart
///
/// Ecran d'accueil du vendeur après connexion : chiffre d'affaires
/// (aujourd'hui / mois — BF-031), commandes en attente d'acceptation,
/// alertes de stock bas (≤ 5 unités — BF-033), Top 5 des produits les
/// plus vendus et Flop 5 des produits à promouvoir (BF-032), ainsi qu'une
/// barre de navigation basse vers les autres écrans vendeur (produits,
/// commandes). Les commandes sont reçues en temps réel via un stream
/// Supabase (voir OrderProvider.listenVendorOrders), tandis que les
/// statistiques agrégées (stock bas, Top5/Flop5) sont chargées
/// ponctuellement (pas de stream) et peuvent être rafraîchies en tirant
/// vers le bas (RefreshIndicator).
class VendorDashboardScreen extends StatefulWidget {
  const VendorDashboardScreen({super.key});
  @override
  State<VendorDashboardScreen> createState() => _VendorDashboardScreenState();
}

class _VendorDashboardScreenState extends State<VendorDashboardScreen> {
  // Service centralisant les requêtes/agrégations Supabase (produits,
  // boutique). Voir lib/services/database_service.dart.
  final _db = DatabaseService();
  // Clé permettant d'ouvrir/fermer le drawer (menu latéral) du Scaffold
  // par code, via `_scaffoldKey.currentState?.openEndDrawer()`.
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  // Produits dont le stock est ≤ 5 unités (BF-033 — alerte stock bas).
  List<ProductModel> _stockBas = [];
  // Les 5 produits les plus commandés de la boutique (BF-031).
  List<ProductModel> _top5 = [];
  // Les 5 produits les moins commandés — candidats à une promotion
  // (BF-032).
  List<ProductModel> _flop5 = [];
  // Infos de la boutique du vendeur (nom, logo, statut ouvert/fermé),
  // chargées séparément des statistiques produits.
  ShopModel? _shop;
  // Résumé de l'abonnement (fonction mon_abonnement, voir
  // supabase/migration_abonnement.sql). null tant que non chargé, ou si
  // la migration n'est pas encore appliquée : aucun bandeau alors.
  Map<String, dynamic>? _abonnement;

  @override
  void initState() {
    super.initState();
    // Chargement initial des statistiques (stock bas, Top5/Flop5) et des
    // infos de la boutique dès l'ouverture de l'écran.
    _loadStats();
    _loadShop();
    _loadAbonnement();
    // Recherche par photo : complète en arrière-plan les empreintes des
    // produits qui n'en ont pas encore (produits créés avant cette
    // fonctionnalité, ou dont le calcul a échoué hors connexion).
    final shopIdPhoto = context.read<AuthProvider>().shopId;
    if (shopIdPhoto != null) {
      RecherchePhotoService.instance.synchroniserBoutique(shopIdPhoto);
    }
    final auth = context.read<AuthProvider>();
    if (auth.currentUser != null) {
      // Démarre l'écoute temps réel (stream Supabase Realtime) des
      // commandes de ce vendeur : toute nouvelle commande ou changement de
      // statut met à jour automatiquement les sections "En attente" et le
      // badge de notification, sans rechargement manuel.
      context.read<OrderProvider>().listenVendorOrders(auth.currentUser!.id);
    }
  }

  /// Charge les informations de la boutique (nom, logo, statut
  /// ouvert/fermé) via une requête Supabase ponctuelle sur la table
  /// `shops`, ciblée sur l'UUID réel de la boutique (`shopId`).
  Future<void> _loadShop() async {
    // IMPORTANT : `auth.shopId` est l'UUID réel de la boutique (résolu via
    // `shops.proprietaire_id`), à utiliser pour toute requête Supabase —
    // ne jamais confondre avec `shopCode` (ex. "MFL-2026-4892"), qui n'est
    // qu'un code d'affichage lisible par l'utilisateur, pas un identifiant
    // de base de données. Cette confusion a été la source de bugs réels
    // plus tôt dans le projet.
    final shopId = context.read<AuthProvider>().shopId;
    if (shopId == null) return;
    final shop = await _db.getShop(shopId);
    if (mounted) setState(() => _shop = shop);
  }

  /// Charge l'état de l'abonnement de la boutique. Une erreur (ex. :
  /// migration_abonnement.sql pas encore exécutée) est ignorée.
  Future<void> _loadAbonnement() async {
    try {
      final abo = await Supabase.instance.client.rpc('mon_abonnement');
      if (mounted && abo != null) {
        setState(() => _abonnement = Map<String, dynamic>.from(abo));
      }
    } catch (_) {}
  }

  /// Recharge les trois listes de statistiques (stock bas, Top5, Flop5)
  /// depuis Supabase via DatabaseService. Utilisée à la fois à
  /// l'ouverture de l'écran et lors d'un "pull to refresh"
  /// (RefreshIndicator plus bas dans `build`).
  Future<void> _loadStats() async {
    final auth = context.read<AuthProvider>();
    if (auth.currentUser == null || auth.shopId == null) return;
    // Encore une fois : on utilise l'UUID réel `shopId`, jamais le
    // `shopCode` d'affichage, pour filtrer les requêtes Supabase.
    final shopId = auth.shopId!;
    // Produits en stock bas (seuil ≤ 5, BF-033).
    final stockBas = await _db.getLowStockProducts(shopId);
    // Top 5 : produits les plus commandés, limité à 5 résultats (BF-031).
    final top5 = await _db.getTopProductsForShop(shopId, limit: 5);
    // Flop 5 : produits les moins commandés, à promouvoir (BF-032).
    final flop5 = await _db.getFlop5Products(shopId);
    if (mounted) setState(() {
      _stockBas = stockBas;
      _top5 = top5;
      _flop5 = flop5;
    });
  }

  @override
  Widget build(BuildContext context) {
    // `watch` reconstruit ce widget à chaque changement d'AuthProvider
    // (ex : résolution du shopId) ou d'OrderProvider (ex : nouvelle
    // commande reçue via le stream temps réel).
    final auth = context.watch<AuthProvider>();
    final orders = context.watch<OrderProvider>();
    final isDark = context.watch<ThemeProvider>().isDarkMode;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AppColors.scaffoldBg(isDark),
      // Menu latéral (drawer) ouvert via l'icône "menu" du header — noter
      // que `headerSubtitle` affiche volontairement le `shopCode` humain
      // (ex. "MFL-2026-4892") car c'est un affichage destiné à
      // l'utilisateur, pas une requête base de données ; les requêtes
      // Supabase, elles, doivent toujours utiliser `auth.shopId` (UUID).
      endDrawer: AppDrawerWidget(
        headerTitle: _shop?.nom ?? context.tr('Ma Boutique'),
        headerSubtitle: auth.currentUser?.shopCode ?? '',
        settingsRoute: '/settings',
        items: [
          DrawerMenuItem(Icons.inventory_2_outlined, context.tr('Mes produits'),
              onTap: () {
            Navigator.pop(context);
            context.push('/vendor/products');
          }),
          DrawerMenuItem(Icons.bar_chart_outlined, context.tr('Stats'), onTap: () {
            Navigator.pop(context);
            context.push('/vendor/stats');
          }),
          DrawerMenuItem(Icons.delivery_dining_outlined, context.tr('Mes livreurs'),
              onTap: () {
            Navigator.pop(context);
            context.push('/vendor/livreurs');
          }),
          DrawerMenuItem(Icons.workspace_premium_outlined, context.tr('Abonnement'),
              onTap: () {
            Navigator.pop(context);
            context.push('/vendor/abonnement').then((_) => _loadAbonnement());
          }),
          DrawerMenuItem(Icons.local_offer_outlined, context.tr('Promotions')),
          DrawerMenuItem(Icons.star_border, context.tr('Avis'), onTap: () {
            Navigator.pop(context);
            context.push('/vendor/reviews');
          }),
        ],
      ),
      body: Column(
        children: [
          // TopBar fonce (bandeau bleu marine en haut de l'écran) : contient
          // DEUX rangées — l'info boutique, PUIS les cartes CA — toutes les
          // deux peintes sur le même fond bleu marine, jan maket la montre.
          Container(
            color: const Color(0xFF061A3A),
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 8,
              bottom: 16, left: 16, right: 16,
            ),
            child: Column(
              // min : sans ça, ce Column (dans un Container à hauteur non
              // bornée) essaierait de remplir une hauteur infinie — c'est
              // ce qui causait le crash "Cannot hit test a render box that
              // has never been laid out" la première fois.
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    // Logo de la boutique (ou initiales générées à partir du
                    // shopCode si aucun logo n'a été téléversé).
                    ShopLogoWidget(
                      logoURL: _shop?.logoUrl,
                      initiales: _shop?.initiales ??
                          auth.currentUser?.shopCode?.substring(0, 2) ?? 'CH',
                      size: 36,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_shop?.nom ?? context.tr('Ma Boutique'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700)),
                          Row(children: [
                            Icon(Icons.circle, size: 7,
                                color: (_shop?.isOpen ?? true)
                                    ? const Color(0xFF1D9E75)
                                    : const Color(0xFFE63946)),
                            const SizedBox(width: 4),
                            Text((_shop?.isOpen ?? true)
                                    ? context.tr('Boutique ouverte') : context.tr('Boutique fermée'),
                                style: const TextStyle(
                                    color: Colors.white54, fontSize: 9)),
                          ]),
                        ],
                      ),
                    ),
                    // Icône cloche de notification : englobée dans un
                    // GestureDetector qui navigue directement vers l'écran des
                    // commandes (`/vendor/orders`) au tap, pour permettre au
                    // vendeur d'accéder rapidement à ses commandes en attente
                    // (BF-031, réactivité vendeur). Un badge rouge avec le
                    // nombre de commandes en attente est superposé (Stack +
                    // Positioned) tant que `orders.enAttente` n'est pas vide.
                    GestureDetector(
                      onTap: () => context.push('/vendor/orders'),
                      child: Stack(
                        children: [
                          Container(
                            width: 34, height: 34,
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.notifications_outlined,
                                color: Colors.white, size: 18),
                          ),
                          // Badge numéroté affiché seulement s'il y a au moins
                          // une commande en attente de traitement.
                          if (orders.enAttente.isNotEmpty)
                            Positioned(
                              top: 4, right: 4,
                              child: Container(
                                width: 14, height: 14,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFE63946),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Text('${orders.enAttente.length}',
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 8,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Bouton menu (icône hamburger) : ouvre le drawer latéral
                    // (endDrawer défini plus haut) via la `_scaffoldKey`.
                    GestureDetector(
                      onTap: () => _scaffoldKey.currentState?.openEndDrawer(),
                      child: Container(
                        width: 34, height: 34,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.menu,
                            color: Colors.white, size: 18),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                // Cartes chiffre d'affaires (CA) — BF-031 : les montants ne
                // viennent pas d'une requête d'agrégation SQL côté serveur,
                // mais sont recalculés côté client (Dart) à partir de la liste
                // complète des commandes du vendeur déjà en mémoire
                // (`orders.ordresVendeur`, reçue via le stream temps réel).
                // Voir `_calculerCA` plus bas.
                Row(children: [
                  _caCard(context.tr('CA Aujourd\'hui'),
                      '${_calculerCA(orders.ordresVendeur, jours: 1).toStringAsFixed(0)} HTG'),
                  const SizedBox(width: 10),
                  _caCardEnAttente(orders.enAttente.length),
                  const SizedBox(width: 10),
                  _caCard(context.tr('Ce mois'),
                      _formatCourt(_calculerCA(orders.ordresVendeur, jours: 30))),
                ]),
              ],
            ),
          ),

          // Contenu principal (scrollable) du tableau de bord : section
          // commandes en attente, alertes stock, Top5/Flop5.
          Expanded(
            child: RefreshIndicator(
              // Tirer vers le bas relance `_loadStats` pour rafraîchir
              // manuellement stock bas / Top5 / Flop5 (les commandes,
              // elles, sont déjà à jour en temps réel via le stream).
              onRefresh: () async {
                _loadAbonnement();
                await _loadStats();
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Bandeau de validation : tant que l'administration
                    // n'a pas approuvé la boutique (ou si elle l'a
                    // suspendue), les clients ne la voient pas.
                    if (_shop != null && _shop!.statutValidation != 'approuvee')
                      _bandeauValidation(_shop!.statutValidation),
                    // Bandeau d'abonnement : fin proche (7 jours ou
                    // moins), période de grâce ou boutique cachée.
                    if (_bandeauAbonnementVisible) _bandeauAbonnement(),
                    // Section "Commandes en attente" : liste des commandes
                    // dont le vendeur doit encore accepter ou refuser la
                    // demande. Le badge affiche leur nombre.
                    _sectionTitle(
                      context.tr('En attente du vendeur'), isDark,
                      badge: orders.enAttente.length,
                    ),
                    orders.enAttente.isEmpty
                        ? _emptyCard(context.tr('Aucune commande en attente'), isDark)
                        // Une carte par commande en attente, construite
                        // directement depuis la liste `orders.enAttente`
                        // (déjà filtrée par OrderProvider).
                        : Column(
                            children: orders.enAttente.map((o) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.surface(isDark),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Zone cliquable (numéro de commande,
                                  // téléphone, adresse, articles) qui ouvre
                                  // l'écran de détail complet de la
                                  // commande en lui transmettant l'objet
                                  // `o` déjà chargé (pas de requête
                                  // supplémentaire).
                                  GestureDetector(
                                    onTap: () => context.push(
                                        '/vendor/order-detail', extra: o),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                            context.tr('Commande #{num}', {'num': o.id.substring(0, 6).toUpperCase()}),
                                            style: TextStyle(
                                                color: AppColors.textPrimaryFor(isDark),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13)),
                                        const SizedBox(height: 4),
                                        Row(children: [
                                          Icon(Icons.phone_iphone,
                                              size: 12, color: AppColors.textSecondaryFor(isDark)),
                                          const SizedBox(width: 4),
                                          Text(o.telephoneClient,
                                              style: TextStyle(
                                                  color: AppColors.textSecondaryFor(isDark),
                                                  fontSize: 11)),
                                        ]),
                                        const SizedBox(height: 2),
                                        Row(children: [
                                          Icon(Icons.location_on_outlined,
                                              size: 12, color: AppColors.textSecondaryFor(isDark)),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                                '${o.adresseLivraison}, ${context.tr(o.zone)}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    color: AppColors.textSecondaryFor(isDark),
                                                    fontSize: 11)),
                                          ),
                                        ]),
                                        const SizedBox(height: 4),
                                        Text(
                                            '${o.items.map((i) => "${i.nom} ×${i.quantite}").join(" · ")} · ${o.total.toStringAsFixed(0)} HTG',
                                            style: TextStyle(
                                                color: AppColors.textPrimaryFor(isDark),
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600)),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  // Deux boutons d'action rapide,
                                  // directement depuis le tableau de bord
                                  // (sans passer par l'écran de détail) :
                                  // "Accepter" change le statut en
                                  // 'acceptee', "Refuser" en 'annulee'. Les
                                  // deux appellent
                                  // `OrderProvider.updateStatut`, qui fait
                                  // un UPDATE Supabase sur la colonne
                                  // `statut` de la table `orders` — la
                                  // commande disparaîtra automatiquement de
                                  // cette section "en attente" dès que le
                                  // stream renverra la mise à jour.
                                  Row(children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          side: const BorderSide(
                                              color: Color(0xFF1D9E75)),
                                          backgroundColor:
                                              const Color(0xFFE8F5EE),
                                        ),
                                        onPressed: () => context
                                            .read<OrderProvider>()
                                            .updateStatut(o.id, 'acceptee'),
                                        icon: const Icon(Icons.check,
                                            size: 16, color: Color(0xFF1D9E75)),
                                        label: Text(context.tr('Accepter'),
                                            style: const TextStyle(
                                                color: Color(0xFF1D9E75),
                                                fontWeight: FontWeight.bold)),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          side: const BorderSide(
                                              color: Color(0xFFE63946)),
                                          backgroundColor:
                                              const Color(0xFFFDEAEA),
                                        ),
                                        onPressed: () => context
                                            .read<OrderProvider>()
                                            .updateStatut(o.id, 'annulee'),
                                        icon: const Icon(Icons.close,
                                            size: 16, color: Color(0xFFE63946)),
                                        label: Text(context.tr('Refuser'),
                                            style: const TextStyle(
                                                color: Color(0xFFE63946),
                                                fontWeight: FontWeight.bold)),
                                      ),
                                    ),
                                  ]),
                                ],
                              ),
                            )).toList(),
                          ),
                    const SizedBox(height: 18),

                    // Section "Alertes stock bas" (BF-033) : produits dont
                    // le stock est descendu à 5 unités ou moins,
                    // pré-chargés dans `_stockBas` par `_loadStats`.
                    _sectionTitle(context.tr('Alertes stock ≤ 5'), isDark,
                        badge: _stockBas.length),
                    _stockBas.isEmpty
                        ? _emptyCard(context.tr('Tous les stocks sont OK'), isDark)
                        : Column(
                            children: _stockBas.map((p) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF3E0),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(children: [
                                const Icon(Icons.warning_amber_rounded,
                                    color: Color(0xFFB8860B), size: 22),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(context.tr('{nom} — {stock} unités', {'nom': p.nom, 'stock': p.stock}),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF7A5C00),
                                              fontSize: 13)),
                                      Text(context.tr('Stock bas'),
                                          style: const TextStyle(
                                              color: Color(0xFF7A5C00),
                                              fontSize: 11)),
                                    ],
                                  ),
                                ),
                                // Bouton "Modifier" — navigue directement
                                // vers l'écran d'édition du produit (avec
                                // son id en `extra`) pour permettre au
                                // vendeur de réapprovisionner rapidement le
                                // stock.
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFF5A623),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(8)),
                                  ),
                                  onPressed: () => context.push(
                                      '/vendor/edit-product', extra: p.id),
                                  child: Text(context.tr('Modifier'),
                                      style: const TextStyle(
                                          fontSize: 12, color: Colors.white)),
                                ),
                              ]),
                            )).toList(),
                          ),
                    const SizedBox(height: 18),

                    // Section "Top 5 produits" (BF-031) : classement des 5
                    // produits ayant le plus de commandes, avec un badge
                    // numéroté (1 à 5) devant chaque nom.
                    _sectionTitle(context.tr('Top 5 produits'), isDark),
                    _top5.isEmpty
                        ? _emptyCard(context.tr('Pas encore de données'), isDark)
                        : Column(
                            children: _top5.asMap().entries.map((e) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.surface(isDark),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(children: [
                                Container(
                                  width: 28, height: 28,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0D2B5E),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Center(
                                    child: Text('${e.key + 1}',
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12)),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(e.value.nom,
                                      style: TextStyle(
                                          color: AppColors.textPrimaryFor(isDark),
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13))),
                                Text(context.tr('{n} cmd', {'n': e.value.totalCommandes}),
                                    style: const TextStyle(
                                        color: Color(0xFF1D9E75),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12)),
                              ]),
                            )).toList(),
                          ),
                    const SizedBox(height: 18),

                    // Section "Flop 5" (BF-032) : les 5 produits les moins
                    // commandés, avec un bouton "Promo rapide" menant à
                    // l'écran de modification du produit (pour y baisser
                    // le prix, par exemple).
                    _sectionTitle(context.tr('Flop 5 — à promouvoir'), isDark),
                    _flop5.isEmpty
                        ? _emptyCard(context.tr('Pas encore de données'), isDark)
                        : Column(
                            children: _flop5.map((p) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.surface(isDark),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(p.nom, style: TextStyle(
                                          color: AppColors.textPrimaryFor(isDark),
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13)),
                                      Text(context.tr('{n} commandes', {'n': p.totalCommandes}),
                                          style: TextStyle(
                                              color: AppColors.textSecondaryFor(isDark),
                                              fontSize: 11)),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => context.push(
                                      '/vendor/edit-product', extra: p.id),
                                  child: Text(context.tr('Promo rapide'),
                                      style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFFE63946))),
                                ),
                              ]),
                            )).toList(),
                          ),
                    const SizedBox(height: 80),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),

      // Barre de navigation basse du vendeur : Dashboard (écran courant,
      // actif), Produits, Commandes. Utilise `context.go` (remplace la
      // route courante, pas d'empilement) pour se comporter comme une
      // vraie navigation par onglets.
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppColors.surface(isDark),
          boxShadow: [BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 12, offset: const Offset(0, -2),
          )],
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                BottomNavItem(icon: Icons.dashboard_outlined,
                    label: context.tr('Dashboard'), active: true, onTap: () {}),
                BottomNavItem(icon: Icons.inventory_2_outlined,
                    label: context.tr('Produits'),
                    onTap: () => context.go('/vendor/products')),
                BottomNavItem(icon: Icons.receipt_long_outlined,
                    label: context.tr('Commandes'),
                    onTap: () => context.go('/vendor/orders')),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Calcule le chiffre d'affaires (CA) sur les [jours] derniers jours
  /// (BF-031), en agrégeant côté client (Dart) la liste des commandes déjà
  /// chargée en mémoire — pas de requête Supabase supplémentaire. On
  /// exclut les commandes annulées (elles ne représentent pas un revenu
  /// réel) et on ne garde que celles créées après le seuil de date calculé
  /// (`now - jours`). Utilisée avec `jours: 1` pour le CA du jour et
  /// `jours: 30` pour le CA du mois.
  double _calculerCA(List<OrderModel> ordres, {required int jours}) {
    final seuil = DateTime.now().subtract(Duration(days: jours));
    return ordres
        .where((o) => o.statut != 'annulee' && o.createdAt.isAfter(seuil))
        .fold(0.0, (sum, o) => sum + o.total);
  }

  // Formate un montant en HTG de façon compacte : au-delà de 1000 HTG, on
  // affiche en milliers arrondis avec un "K" (ex : 2500 -> "3K HTG") pour
  // que la carte "Ce mois" reste lisible sur un petit espace.
  String _formatCourt(double v) =>
      v >= 1000 ? '${(v / 1000).toStringAsFixed(0)}K HTG' : '${v.toStringAsFixed(0)} HTG';

  // Carte rouge mettant en avant le nombre de commandes en attente
  // (élément visuellement distinct des cartes CA classiques, pour attirer
  // l'attention du vendeur).
  Widget _caCardEnAttente(int nb) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFE63946),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
        Text(context.tr('En attente'), style: const TextStyle(
            fontSize: 10, color: Colors.white70)),
        const SizedBox(height: 4),
        Text('$nb', style: const TextStyle(
            fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
        Text(context.tr('Commandes'), style: const TextStyle(
            fontSize: 9, color: Colors.white70)),
      ]),
    ),
  );

  // Carte blanche générique affichant un libellé et une valeur (ex : "CA
  // Aujourd'hui" / "1500 HTG"), réutilisée pour les cartes CA du jour et
  // du mois.
  Widget _caCard(String label, String valeur) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [BoxShadow(
          color: Colors.black.withOpacity(0.04),
          blurRadius: 6, offset: const Offset(0, 2),
        )],
      ),
      child: Column(children: [
        Text(label, style: const TextStyle(
            fontSize: 10, color: Color(0xFF666666))),
        const SizedBox(height: 4),
        Text(valeur, style: const TextStyle(
            fontSize: 12, fontWeight: FontWeight.bold,
            color: Color(0xFF0D2B5E))),
      ]),
    ),
  );

  // Titre de section avec un badge numéroté optionnel (ex : "En attente du
  // vendeur" + badge rouge "3") affiché seulement si `badge > 0`.
  /// Bandeau affiché quand la boutique n'est pas (ou plus) approuvée par
  /// l'administration CommercHaiti.
  Widget _bandeauValidation(String statut) {
    final suspendue = statut == 'suspendue';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: suspendue ? const Color(0xFFFDEAEA) : const Color(0xFFFFF4E0),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        Icon(suspendue ? Icons.block : Icons.hourglass_top,
            color: suspendue ? const Color(0xFFE63946) : const Color(0xFFF5A623)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            suspendue
                ? context.tr('Boutique suspendue par l\'administration : elle n\'est '
                    'plus visible des clients. Contactez CommercHaiti.')
                : context.tr('Boutique en attente d\'approbation : elle sera visible '
                    'des clients dès qu\'un administrateur l\'aura validée.'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ]),
    );
  }

  bool get _bandeauAbonnementVisible {
    final abo = _abonnement;
    if (abo == null) return false;
    final etat = abo['etat'];
    if (etat == 'grace' || etat == 'expire') return true;
    final fin = DateTime.tryParse(abo['abonnement_fin'] ?? '');
    return etat == 'actif' &&
        fin != null &&
        fin.difference(DateTime.now()).inDays <= 7;
  }

  /// Bandeau d'abonnement ; un appui ouvre l'écran « Abonnement ».
  Widget _bandeauAbonnement() {
    final abo = _abonnement!;
    final etat = abo['etat'];
    final cachee = etat == 'expire' && abo['masquage_auto'] == true;
    final fin = DateTime.tryParse(abo['abonnement_fin'] ?? '');
    final finGrace = DateTime.tryParse(abo['fin_grace'] ?? '');
    final String texte;
    if (cachee) {
      texte = context.tr('Abonnement expiré : votre boutique est cachée aux clients. '
          'Touchez ici pour payer.');
    } else if (etat == 'actif') {
      texte = context.tr('Votre abonnement se termine le {date}. Touchez ici pour payer.',
          {'date': fin == null ? '' : dateCourte(fin)});
    } else {
      texte = abo['masquage_auto'] == true && finGrace != null
          ? context.tr('Abonnement expiré : payez avant le {date} pour que votre '
              'boutique reste visible. Touchez ici.', {'date': dateCourte(finGrace)})
          : context.tr('Abonnement expiré. Touchez ici pour payer.');
    }
    return GestureDetector(
      onTap: () => context.push('/vendor/abonnement').then((_) => _loadAbonnement()),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cachee ? const Color(0xFFFDEAEA) : const Color(0xFFFFF4E0),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          Icon(cachee ? Icons.block : Icons.workspace_premium_outlined,
              color: cachee ? const Color(0xFFE63946) : const Color(0xFFF5A623)),
          const SizedBox(width: 10),
          Expanded(child: Text(texte, style: const TextStyle(fontSize: 12))),
          const Icon(Icons.chevron_right, size: 18),
        ]),
      ),
    );
  }

  Widget _sectionTitle(String t, bool isDark, {int badge = 0}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(children: [
      Text(t, style: TextStyle(
          fontSize: 14, fontWeight: FontWeight.bold,
          color: AppColors.textPrimaryFor(isDark))),
      if (badge > 0) ...[
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFE63946),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text('$badge',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold)),
        ),
      ],
    ]),
  );

  // Message d'état vide affiché quand une section n'a pas encore de
  // données (ex : aucune commande en attente, aucune alerte de stock).
  Widget _emptyCard(String msg, bool isDark) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    margin: const EdgeInsets.only(bottom: 4),
    decoration: BoxDecoration(
      color: AppColors.surface(isDark),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(msg,
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.textSecondaryFor(isDark), fontSize: 13)),
  );
}

