import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../providers/auth_provider.dart';
import '../../providers/theme_provider.dart';
import '../../constants/app_colors.dart';
import '../../l10n/langue_selecteur.dart';
import '../../widgets/anprent_parametre_tile.dart';
import '../../l10n/traduction.dart';

/// Paramètres Client — Falexson MERCIVAL
/// Branch : feature/ui-settings
/// Path : lib/screens/settings/params_screen.dart
///
/// Écran de paramètres côté CLIENT (pendant du SettingsScreen côté
/// vendeur). Structure et logique très similaires : gestion du profil
/// (nom, adresse, favoris), préférences de notification locales
/// (SharedPreferences), apparence (mode sombre via ThemeProvider),
/// changement de mot de passe (Supabase Auth) et déconnexion. La section
/// "boutique" du SettingsScreen vendeur est ici remplacée par une section
/// "Mon profil" adaptée au client.
class ParamsScreen extends StatefulWidget {
  const ParamsScreen({super.key});

  @override
  State<ParamsScreen> createState() => _ParamsScreenState();
}

class _ParamsScreenState extends State<ParamsScreen> {
  // Préférences de notification locales (persistées sur l'appareil via
  // SharedPreferences, indépendamment du compte/serveur) : être notifié
  // du suivi de ses commandes, et des promotions/offres.
  bool _notifCommande = true;
  bool _notifPromos = true;
  // Nouveaux produits des boutiques favorites (stocké sur le serveur,
  // colonne users.notif_nouveaux_produits, car c'est le serveur qui
  // décide d'envoyer la notification).
  bool _notifNouveauxProduits = true;
  // Indique si le chargement initial des préférences est en cours.
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  // Charge les préférences de notification depuis le stockage local au
  // démarrage de l'écran.
  Future<void> _charger() async {
    final prefs = await SharedPreferences.getInstance();
    // `mounted` vérifié après le `await` : l'écran aurait pu être fermé
    // avant que SharedPreferences ait fini de répondre.
    if (mounted) {
      setState(() {
        _notifCommande = prefs.getBool('notif_suivi_commande') ?? true;
        _notifPromos = prefs.getBool('notif_promos') ?? true;
        _isLoading = false;
      });
    }
    _chargerPrefsServeur();
  }

  // Les préférences qui pilotent les notifications envoyées par le
  // serveur (suivi de commande, nouveaux produits) sont aussi stockées
  // dans la table users : on affiche la valeur du serveur si elle existe.
  Future<void> _chargerPrefsServeur() async {
    final uid = context.read<AuthProvider>().currentUser?.id;
    if (uid == null) return;
    try {
      final row = await Supabase.instance.client
          .from('users')
          .select('notif_commandes, notif_nouveaux_produits')
          .eq('id', uid)
          .maybeSingle();
      if (row == null || !mounted) return;
      setState(() {
        _notifCommande = row['notif_commandes'] ?? _notifCommande;
        _notifNouveauxProduits =
            row['notif_nouveaux_produits'] ?? _notifNouveauxProduits;
      });
    } catch (e) {
      // Migration notifications pas encore exécutée : on garde les
      // valeurs locales.
      debugPrint('ParamsScreen: préférences serveur indisponibles ($e)');
    }
  }

  Future<void> _enregistrerPrefServeur(String colonne, bool value) async {
    final uid = context.read<AuthProvider>().currentUser?.id;
    if (uid == null) return;
    try {
      await Supabase.instance.client
          .from('users')
          .update({colonne: value})
          .eq('id', uid);
    } catch (e) {
      debugPrint('ParamsScreen: enregistrement de $colonne impossible ($e)');
    }
  }

  // Enregistre immédiatement une préférence booléenne dans
  // SharedPreferences dès qu'un switch est basculé par l'utilisateur.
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
  // le `context` de l'appelant plutôt que d'utiliser le `context` implicite
  // du State, car elle est appelée depuis l'intérieur du `builder` de
  // ListTile dans `build()`. Après chaque `await` (attente de la boîte de
  // dialogue, puis appel réseau `updatePassword`), on revérifie
  // systématiquement `context.mounted` avant de réutiliser ce `context`
  // (pour afficher un SnackBar) : c'est le pattern classique
  // "use_build_context_synchronously" — un `BuildContext` peut devenir
  // invalide pendant une opération asynchrone si l'utilisateur a
  // entre-temps quitté l'écran, et l'utiliser dans ce cas provoquerait une
  // erreur ou un comportement indéfini.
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
      // `context.mounted` revérifié après ce `await`.
      // `context.go('/role-selection')` REMPLACE toute la pile de
      // navigation (au lieu de push()) : c'est essentiel ici, car on ne
      // veut surtout pas qu'un utilisateur déconnecté puisse appuyer sur
      // "retour" pour se retrouver de nouveau sur un écran protégé de
      // l'application (paramètres, accueil client...).
      if (context.mounted) context.go('/role-selection');
    }
  }

  @override
  Widget build(BuildContext context) {
    // `watch` : on veut que le switch "Mode sombre" et les infos du
    // profil se rafraîchissent automatiquement si le thème ou
    // l'utilisateur connecté changent pendant que cet écran est affiché.
    final theme = context.watch<ThemeProvider>();
    final isDark = theme.isDarkMode;
    final user = context.watch<AuthProvider>().currentUser;

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg(isDark),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D2B5E),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new),
          // Navigator.of(context).pop() (et non context.go()) : cet écran
          // est atteint en empilant une route (push depuis l'accueil
          // client), donc un simple retour en arrière classique est
          // adapté et sûr ici.
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(context.tr('Paramètres')),
      ),
      // Spinner tant que le chargement initial (_charger()) n'est pas
      // terminé, sinon la liste complète des réglages.
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                _sectionTitle('Mon profil', isDark),
                // Ces items naviguent vers l'écran d'édition de profil ou
                // de favoris ; `push()` (empile la route) car on veut
                // revenir naturellement à cet écran de paramètres après
                // édition.
                _item(Icons.person_outline, 'Informations personnelles',
                    user?.nom, () => context.push('/client/edit-profile'), isDark),
                _item(Icons.location_on_outlined, 'Adresse de livraison',
                    user?.adresse, () => context.push('/client/edit-profile'), isDark),
                _item(Icons.favorite_border, 'Mes favoris', null,
                    () => context.push('/client/favorites'), isDark),
                const Divider(),

                _sectionTitle('Notifications', isDark),
                // "Suivi de commande" et "Nouveaux produits" sont aussi
                // enregistrés sur le serveur (table users) : ce sont eux
                // qui décident si une notification est envoyée.
                // "Promotions" reste local (SharedPreferences).
                _switchItem(Icons.local_shipping_outlined,
                    'Suivi de commande', 'Statut, livraison',
                    _notifCommande, (v) {
                  setState(() => _notifCommande = v);
                  _toggleNotifPref('notif_suivi_commande', v);
                  _enregistrerPrefServeur('notif_commandes', v);
                }, isDark),
                _switchItem(Icons.new_releases_outlined,
                    'Nouveaux produits', 'De mes boutiques favorites',
                    _notifNouveauxProduits, (v) {
                  setState(() => _notifNouveauxProduits = v);
                  _enregistrerPrefServeur('notif_nouveaux_produits', v);
                }, isDark),
                _switchItem(Icons.local_offer_outlined,
                    'Promotions', 'Nouvelles offres et réductions',
                    _notifPromos, (v) {
                  setState(() => _notifPromos = v);
                  _toggleNotifPref('notif_promos', v);
                }, isDark),
                const Divider(),

                _sectionTitle('Apparence', isDark),
                // Switch "Mode sombre" : délègue au ThemeProvider, qui
                // applique le changement à toute l'application.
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
                // Items informatifs : `onTap` à `null` pour les deux,
                // donc pas de flèche ">" ni de réaction au clic (voir
                // `_item` plus bas).
                _item(Icons.info_outline, 'CommercHaiti v1.0',
                    'ITAC · 2025-2026', null, isDark),
                _item(Icons.privacy_tip_outlined, 'Confidentialité', null, null, isDark),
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

  // Petit helper : titre de section en majuscules (ex. "MON PROFIL"),
  // utilisé pour regrouper visuellement les items ci-dessous en catégories.
  Widget _sectionTitle(String t, bool isDark) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(context.tr(t).toUpperCase(),
            style: TextStyle(fontSize: 11,
                fontWeight: FontWeight.bold,
                color: AppColors.textSecondaryFor(isDark), letterSpacing: 1)),
      );

  // Petit helper : ligne de paramètre standard (icône + titre + sous-titre
  // optionnel + flèche ">" si cliquable). Si `onTap` est `null`, l'item
  // devient purement informatif (pas de flèche, pas de réaction au clic).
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
  // (notifications, mode sombre).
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
