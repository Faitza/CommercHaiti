import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../providers/auth_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/database_service.dart';
import '../../models/shop_model.dart';
import '../../constants/app_colors.dart';
import '../../widgets/horaire_boutique_widget.dart';
import '../../l10n/langue_selecteur.dart';
import '../../widgets/anprent_parametre_tile.dart';
import '../../l10n/traduction.dart';

/// Paramètres Vendeur — Falexson MERCIVAL
/// Branch : feature/ui-settings
/// Path : lib/screens/settings/settings_screen.dart
///
/// Écran de paramètres côté VENDEUR (pendant du ParamsScreen côté client).
/// Regroupe : gestion basique de la boutique (logo, infos, zones, ouverture/
/// suspension), préférences de notifications (stockées localement via
/// SharedPreferences), apparence (mode sombre via ThemeProvider),
/// changement de mot de passe (Supabase Auth) et déconnexion.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Service d'accès à la base de données (lecture/écriture de la boutique).
  final _db = DatabaseService();
  // Boutique du vendeur connecté, chargée de façon asynchrone dans
  // `_charger()`. Reste `null` tant que le chargement n'est pas terminé.
  ShopModel? _shop;
  // Préférences de notification locales (stockées sur l'appareil via
  // SharedPreferences, pas en base de données) : activer le son à chaque
  // nouvelle commande, et être alerté quand le stock d'un produit est bas.
  bool _sonNouvelleCommande = true;
  bool _alerteStockBas = true;
  // Indique si le chargement initial (boutique + préférences) est en
  // cours ; affiche un spinner tant que c'est `true`.
  bool _isLoading = true;
  // Horaire de la boutique en cours d'édition (section "Horaire").
  TimeOfDay? _ouverture;
  TimeOfDay? _fermeture;
  List<String> _jours = [];
  bool _isSavingHoraire = false;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  // Charge en une fois toutes les données nécessaires à l'affichage de
  // l'écran : la boutique du vendeur (depuis Supabase via DatabaseService)
  // et les préférences de notification (depuis le stockage local
  // SharedPreferences, qui persiste sur l'appareil entre les sessions).
  Future<void> _charger() async {
    final shopId = context.read<AuthProvider>().shopId;
    final prefs = await SharedPreferences.getInstance();
    ShopModel? shop;
    if (shopId != null) shop = await _db.getShop(shopId);
    // `mounted` est vérifié ici car on est après plusieurs `await` : le
    // widget aurait pu être démonté entre-temps (utilisateur ayant quitté
    // l'écran avant la fin du chargement). Appeler `setState` sur un widget
    // démonté provoquerait une exception.
    if (mounted) {
      setState(() {
        _shop = shop;
        _ouverture = HoraireBoutiqueWidget.depuisTexte(shop?.horaireOuverture);
        _fermeture = HoraireBoutiqueWidget.depuisTexte(shop?.horaireFermeture);
        _jours = List<String>.from(shop?.joursOuverture ?? const []);
        _sonNouvelleCommande = prefs.getBool('notif_nouvelle_commande') ?? true;
        _alerteStockBas = prefs.getBool('notif_stock_bas') ?? true;
        _isLoading = false;
      });
    }
  }

  // Recharge la boutique (après un forçage ouvert/fermé ou un nouvel
  // horaire) pour rafraîchir le statut affiché.
  Future<void> _rechargerBoutique() async {
    if (_shop == null) return;
    final shop = await _db.getShop(_shop!.id);
    if (mounted && shop != null) setState(() => _shop = shop);
  }

  // Enregistre l'horaire (heures + jours de travail) de la boutique.
  Future<void> _enregistrerHoraire() async {
    if (_shop == null) return;
    if (_ouverture == null || _fermeture == null ||
        _ouverture == _fermeture || _jours.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(traduire('Horaire incomplet : heures d\'ouverture et de '
            'fermeture différentes, et au moins un jour de travail')),
        backgroundColor: const Color(0xFFE63946),
      ));
      return;
    }
    setState(() => _isSavingHoraire = true);
    try {
      await _db.updateShop(_shop!.id, {
        'horaire_ouverture': HoraireBoutiqueWidget.versTexte(_ouverture),
        'horaire_fermeture': HoraireBoutiqueWidget.versTexte(_fermeture),
        'jours_ouverture': _jours,
      });
      await _rechargerBoutique();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(traduire('Horaire enregistré')),
          backgroundColor: const Color(0xFF1D9E75),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(traduire('Erreur : {erreur}', {'erreur': e.toString()})),
          backgroundColor: const Color(0xFFE63946),
        ));
      }
    } finally {
      if (mounted) setState(() => _isSavingHoraire = false);
    }
  }

  // Enregistre une préférence booléenne (clé/valeur) dans le stockage
  // local SharedPreferences. Utilisé pour les deux switches de
  // notification ci-dessus : contrairement aux réglages de la boutique
  // (stockés en base via Supabase), ces préférences sont propres à
  // l'appareil et ne sont pas synchronisées entre plusieurs appareils.
  Future<void> _toggleNotifPref(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  // Flux de changement de mot de passe : affiche une boîte de dialogue avec
  // un champ masqué, valide la longueur minimale, puis appelle
  // AuthProvider.updatePassword (qui utilise Supabase Auth `updateUser` en
  // interne pour changer le mot de passe du compte connecté).
  //
  // Remarque sur `BuildContext context` en paramètre : cette méthode reçoit
  // le `context` de l'appelant (plutôt que d'utiliser directement le
  // `context` implicite du State) car elle est aussi appelée depuis
  // l'intérieur d'un `builder` de ListTile dans `build()`. Après chaque
  // `await` (attente de la boîte de dialogue, puis appel réseau
  // `updatePassword`), on revérifie systématiquement `context.mounted`
  // avant de réutiliser ce `context` (pour afficher un SnackBar) : c'est le
  // pattern classique "use_build_context_synchronously" — un `BuildContext`
  // peut devenir invalide pendant une opération asynchrone si l'utilisateur
  // a entre-temps quitté l'écran, et l'utiliser dans ce cas provoquerait
  // une erreur ou un comportement indéfini.
  Future<void> _changerMotDePasse(BuildContext context) async {
    final ctrl = TextEditingController();
    // Affiche la boîte de dialogue et ATTEND que l'utilisateur la ferme.
    // `showDialog<String>` renvoie soit le texte saisi (si "Valider" est
    // pressé, via `Navigator.pop(context, ctrl.text)`), soit `null` (si
    // l'utilisateur annule ou ferme la boîte autrement).
    final nouveau = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('Changer le mot de passe')),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: InputDecoration(
              hintText: ctx.tr('Nouveau mot de passe (min. 6 caractères)')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context),
              child: Text(ctx.tr('Annuler'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D2B5E)),
            onPressed: () => Navigator.pop(context, ctrl.text),
            child: Text(ctx.tr('Valider'), style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    // Annulation ou champ vide : on ne fait rien de plus.
    if (nouveau == null || nouveau.isEmpty) return;
    // Validation locale simple (côté client) de la longueur minimale, avant
    // même de contacter le serveur — évite un aller-retour réseau inutile
    // pour un mot de passe qui serait de toute façon rejeté.
    if (nouveau.length < 6) {
      // Vérification `context.mounted` après le `await showDialog` :
      // l'écran aurait pu être fermé pendant que la boîte de dialogue était
      // ouverte.
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(traduire('Mot de passe trop court — minimum 6 caractères')),
          backgroundColor: const Color(0xFFE63946),
        ));
      }
      return;
    }
    try {
      // Appel réseau vers Supabase Auth pour effectivement changer le mot
      // de passe du compte actuellement connecté.
      await context.read<AuthProvider>().updatePassword(nouveau);
      // Nouvelle vérification `context.mounted` après ce second `await`.
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(traduire('Mot de passe modifié avec succès')),
          backgroundColor: const Color(0xFF1D9E75),
        ));
      }
    } catch (e) {
      // En cas d'erreur (ex. session expirée, problème réseau), on informe
      // l'utilisateur avec le message d'erreur brut.
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(traduire('Erreur : {erreur}', {'erreur': e.toString()})),
          backgroundColor: const Color(0xFFE63946),
        ));
      }
    }
  }

  // Flux de déconnexion : demande confirmation, puis appelle
  // AuthProvider.signOut() (déconnexion Supabase Auth) et redirige vers
  // l'écran de sélection de rôle.
  Future<void> _deconnecter(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('Se déconnecter ?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: Text(ctx.tr('Annuler'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE63946)),
            onPressed: () => Navigator.pop(context, true),
            child: Text(ctx.tr('Déconnexion'),
                style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm == true) {
      // Attente de la déconnexion effective côté Supabase avant de
      // naviguer, pour être sûr que la session est bien terminée.
      await context.read<AuthProvider>().signOut();
      // `context.mounted` revérifié après ce `await` : même logique que
      // plus haut, l'écran pourrait avoir été démonté entre-temps.
      // `context.go('/role-selection')` REMPLACE toute la pile de
      // navigation (au lieu de push()) : c'est essentiel ici, car on ne
      // veut surtout pas qu'un utilisateur déconnecté puisse appuyer sur
      // "retour" pour se retrouver de nouveau sur un écran protégé de
      // l'application (paramètres, tableau de bord...).
      if (context.mounted) context.go('/role-selection');
    }
  }

  @override
  Widget build(BuildContext context) {
    // `watch` : on veut que le switch "Mode sombre" reflète en temps réel
    // l'état courant du thème (utile si le thème est aussi modifié
    // ailleurs dans l'app).
    final theme = context.watch<ThemeProvider>();
    final isDark = theme.isDarkMode;

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg(isDark),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D2B5E),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new),
          // Ici on utilise Navigator.of(context).pop() (et non
          // context.go()) : contrairement aux écrans de commande, cet
          // écran de paramètres est accédé en "empilant" une route
          // (push depuis le tableau de bord vendeur), donc un simple
          // retour en arrière classique est le comportement attendu et
          // sûr (il n'y a pas de risque de revenir sur un état incohérent
          // comme un formulaire déjà soumis).
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(context.tr('Paramètres')),
      ),
      // Affiche un spinner tant que le chargement initial (_charger())
      // n'est pas terminé, sinon la liste complète des réglages.
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                _sectionTitle('Ma boutique', isDark),
                // Ces trois items naviguent tous vers le même écran
                // d'édition de boutique ('/vendor/edit-shop') ; seul le
                // sous-titre affiché diffère selon l'aspect mis en avant
                // (logo, infos générales, zones de livraison). `push()`
                // est utilisé ici (empile la route) car on veut pouvoir
                // revenir naturellement aux paramètres après édition.
                _item(Icons.image_outlined, 'Logo de la boutique',
                    context.tr('Modifier ou remplacer'),
                    () => context.push('/vendor/edit-shop'), isDark),
                _item(Icons.edit_outlined, 'Informations boutique',
                    context.tr('Nom, description, horaires'),
                    () => context.push('/vendor/edit-shop'), isDark),
                _item(Icons.location_on_outlined, 'Zones de livraison',
                    _shop?.zonesLivraison.map((z) => context.tr(z.zone)).join(', ') ?? '',
                    () => context.push('/vendor/edit-shop'), isDark),
                _item(Icons.delivery_dining_outlined, 'Mes livreurs',
                    context.tr('Personnes qui livrent vos commandes'),
                    () => context.push('/vendor/livreurs'), isDark),
                const Divider(),

                // Horaire automatique : statut actuel, forçage manuel
                // ("Ouvrir maintenant" / "Fermer maintenant") et choix
                // des heures + jours de travail.
                if (_shop != null) ...[
                  _sectionTitle('Horaire', isDark),
                  Container(
                    color: AppColors.surface(isDark),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ForcerStatutWidget(
                          shop: _shop!,
                          isDark: isDark,
                          onChanged: _rechargerBoutique,
                        ),
                        const SizedBox(height: 16),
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
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.navy,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed:
                                _isSavingHoraire ? null : _enregistrerHoraire,
                            child: Text(
                                _isSavingHoraire
                                    ? context.tr('Enregistrement…')
                                    : context.tr('Enregistrer l\'horaire'),
                                style: const TextStyle(color: Colors.white)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const Divider(),

                _sectionTitle('Notifications', isDark),
                // Ces deux switches ne touchent QUE le stockage local
                // (SharedPreferences) — pas de requête serveur — donc la
                // mise à jour est instantanée et fonctionne même hors
                // ligne.
                _switchItem(Icons.notifications_active_outlined,
                    'Son nouvelle commande', null,
                    _sonNouvelleCommande,
                    (v) {
                  setState(() => _sonNouvelleCommande = v);
                  _toggleNotifPref('notif_nouvelle_commande', v);
                }, isDark),
                _switchItem(Icons.warning_amber_rounded,
                    'Alerte stock bas', 'Quand stock ≤ 5',
                    _alerteStockBas,
                    (v) {
                  setState(() => _alerteStockBas = v);
                  _toggleNotifPref('notif_stock_bas', v);
                }, isDark),
                const Divider(),

                _sectionTitle('Apparence', isDark),
                // Switch "Mode sombre" : délègue directement au
                // ThemeProvider (qui applique le changement de thème à
                // toute l'application et le persiste, probablement lui
                // aussi via SharedPreferences, pour que le choix soit
                // conservé au prochain lancement de l'app).
                _switchItem(Icons.dark_mode_outlined, 'Mode sombre', null,
                    theme.isDarkMode,
                    (v) => context.read<ThemeProvider>().toggle(v), isDark),
                LangueParametreTile(isDark: isDark),
                const Divider(),

                _sectionTitle('Sécurité', isDark),
                _item(Icons.lock_outline, 'Changer le mot de passe', null,
                    () => _changerMotDePasse(context), isDark),
                AnprentParametreTile(isDark: isDark),
                const Divider(),

                _sectionTitle('À propos', isDark),
                // Item purement informatif : `onTap` est `null`, donc pas
                // de flèche ">" affichée (voir `_item` plus bas) et aucune
                // action au clic.
                _item(Icons.info_outline, 'CommercHaiti v1.0',
                    'ITAC · 2025-2026', null, isDark),
                const SizedBox(height: 16),

                // Bouton de déconnexion, mis en évidence visuellement
                // (fond rouge clair, texte rouge) pour signaler une action
                // sensible.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Material(
                    color: isDark ? const Color(0xFF3A1F1F) : const Color(0xFFFCE9E9),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _deconnecter(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Center(
                          child: Text(context.tr('Déconnexion'),
                              style: const TextStyle(
                                  color: Color(0xFFE63946),
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
    );
  }

  // Petit helper : titre de section en majuscules (ex. "MA BOUTIQUE"),
  // utilisé pour regrouper visuellement les items ci-dessous en catégories.
  Widget _sectionTitle(String t, bool isDark) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(context.tr(t).toUpperCase(),
            style: TextStyle(fontSize: 11,
                fontWeight: FontWeight.bold,
                color: AppColors.textSecondaryFor(isDark), letterSpacing: 1)),
      );

  // Petit helper : ligne de paramètre standard (icône + titre + sous-titre
  // optionnel + flèche ">" si cliquable). Utilisé pour toutes les entrées
  // qui déclenchent une navigation ou une action ponctuelle (pas un
  // interrupteur on/off, voir `_switchItem` pour ça). Si `onTap` est
  // `null`, l'item devient purement informatif (pas de flèche, pas de
  // réaction au clic) — voir l'item "CommercHaiti v1.0" plus haut.
  Widget _item(IconData icon, String label, String? sous, VoidCallback? onTap,
          bool isDark) =>
      ListTile(
        tileColor: AppColors.surface(isDark),
        leading: Icon(icon, color: AppColors.accentFor(isDark)),
        title: Text(context.tr(label),
            style: TextStyle(
                color: AppColors.textPrimaryFor(isDark), fontWeight: FontWeight.w600)),
        subtitle: sous != null && sous.isNotEmpty
            ? Text(sous, style: TextStyle(
                fontSize: 12, color: AppColors.textSecondaryFor(isDark)))
            : null,
        trailing: onTap != null
            ? Icon(Icons.chevron_right, color: AppColors.borderColor(isDark))
            : null,
        onTap: onTap,
      );

  // Petit helper : ligne de paramètre avec interrupteur on/off
  // (SwitchListTile), utilisée pour tous les réglages booléens de l'écran
  // (suspension boutique, notifications, mode sombre).
  Widget _switchItem(IconData icon, String label, String? sous,
          bool value, ValueChanged<bool> onChanged, bool isDark) =>
      SwitchListTile(
        tileColor: AppColors.surface(isDark),
        secondary: Icon(icon, color: AppColors.accentFor(isDark)),
        title: Text(context.tr(label),
            style: TextStyle(
                color: AppColors.textPrimaryFor(isDark), fontWeight: FontWeight.w600)),
        subtitle: sous != null
            ? Text(context.tr(sous), style: TextStyle(
                fontSize: 12, color: AppColors.textSecondaryFor(isDark)))
            : null,
        value: value,
        onChanged: onChanged,
        activeColor: const Color(0xFF1D9E75),
      );
}
