import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/user_model.dart';
import '../services/anprent_service.dart';
import '../services/auth_service.dart';
import '../services/push_service.dart';
import '../services/reseau_service.dart';
import '../l10n/traduction.dart';

/// Provider authentification — Faitza COLAS
/// Branch : feature/auth-roles
/// Path : lib/providers/auth_provider.dart
///
/// Centralise tout l'état lié à l'authentification : utilisateur
/// connecté, chargement, erreurs, et — pour les vendeurs — l'identifiant
/// de leur boutique. Écoute aussi en continu les changements de session
/// Supabase (connexion/déconnexion déclenchées ailleurs, ex : lien
/// magique par email) pour garder l'état de l'app synchronisé.
class AuthProvider extends ChangeNotifier {
  /// Service dédié qui encapsule les appels bruts à Supabase Auth
  /// (signIn, signUp, signOut, etc.).
  final AuthService _authService = AuthService();
  /// Client Supabase global, utilisé ici pour des requêtes directes
  /// (ex : résoudre l'id de la boutique du vendeur).
  final _supabase = Supabase.instance.client;

  /// Utilisateur actuellement connecté, ou null si personne n'est connecté.
  UserModel? _currentUser;
  /// Indique si une opération d'authentification est en cours.
  bool _isLoading = false;
  /// Dernier message d'erreur (déjà traduit en français lisible) à
  /// afficher à l'utilisateur.
  String? _errorMessage;

  /// id réel de la boutique (shops.id — uuid), distinct de shopCode qui
  /// n'est qu'un identifiant lisible. Résolu via shops.proprietaire_id.
  String? _shopId;

  /// true seulement quand la base a CONFIRMÉ que ce vendeur n'a aucune
  /// boutique (requête réussie, aucune ligne). Reste false en cas
  /// d'erreur réseau, pour ne pas renvoyer un vendeur qui a déjà une
  /// boutique vers l'écran de création (risque de doublon).
  bool _sansBoutique = false;

  /// Terminé quand la session gardée sur le téléphone a été relue au
  /// démarrage (profil chargé ou personne de connecté). Le splash
  /// l'attend avant de choisir l'écran suivant.
  final Completer<void> _pret = Completer<void>();

  /// true quand l'app a été rouverte avec une session existante et que
  /// l'utilisateur a activé le déverrouillage par empreinte : le routeur
  /// envoie vers /verrou tant que l'empreinte n'a pas été vérifiée.
  bool _verrouille = false;

  /// Expose l'utilisateur connecté.
  UserModel? get currentUser => _currentUser;
  /// Indique si une opération est en cours.
  bool get isLoading         => _isLoading;
  /// Message d'erreur courant.
  String? get errorMessage   => _errorMessage;
  /// Vrai si un utilisateur est actuellement connecté.
  bool get isLoggedIn        => _currentUser != null;
  /// Vrai si l'utilisateur connecté est un vendeur.
  bool get isSeller          => _currentUser?.role == 'seller';
  /// Vrai si l'utilisateur connecté est un client.
  bool get isCustomer        => _currentUser?.role == 'customer';
  /// Prénom de l'utilisateur connecté, ou une valeur de repli générique
  /// si personne n'est connecté (évite un null lors de l'affichage).
  String get prenom          => _currentUser?.prenom ?? traduire('Utilisateur');
  /// Identifiant réel (uuid) de la boutique du vendeur connecté, ou
  /// null si le vendeur n'a pas encore créé de boutique / n'est pas vendeur.
  String? get shopId         => _shopId;
  /// Vendeur inscrit dont la création de boutique n'a pas abouti
  /// (erreur à l'enregistrement, app fermée avant la fin…). Le routeur
  /// le renvoie vers /create-shop au lieu d'un tableau de bord vide.
  bool get sansBoutique      => _sansBoutique;
  /// Voir [_verrouille].
  bool get verrouille        => _verrouille;

  /// Attend la relecture de la session au démarrage (au plus 8 s, pour
  /// ne jamais bloquer le splash si le réseau ne répond pas).
  Future<void> get pret => _pret.future
      .timeout(const Duration(seconds: 8), onTimeout: () {});

  /// Appelé par l'écran de verrou une fois l'empreinte vérifiée.
  void deverrouiller() {
    _verrouille = false;
    notifyListeners();
  }

  /// À la création du provider, on démarre immédiatement l'écoute des
  /// changements de session Supabase.
  AuthProvider() {
    _initAuthListener();
  }

  /// Écoute les changements de connexion Supabase
  /// S'abonne au flux d'événements d'authentification de Supabase :
  /// à chaque connexion ou déconnexion (même déclenchée par un autre
  /// mécanisme, comme un lien de confirmation email), ce callback est
  /// invoqué pour garder _currentUser synchronisé avec la vraie session.
  void _initAuthListener() {
    _authService.authStateChanges.listen((AuthState state) async {
      // initialSession : au démarrage de l'app, Supabase relit la session
      // gardée sur le téléphone (jeton de rafraîchissement). Avant, seul
      // signedIn était écouté : une personne déjà connectée était donc
      // vue comme déconnectée à chaque réouverture de l'app et devait
      // retaper son email et son mot de passe.
      if (state.event == AuthChangeEvent.initialSession) {
        final uid = state.session?.user.id;
        if (uid != null) {
          await _chargerProfil(uid);
          // Verrou par empreinte : demandé seulement quand une session
          // existante est rouverte (pas juste après une connexion).
          _verrouille =
              _currentUser != null && await AnprentService.estActive();
          notifyListeners();
        }
        _marquerPret();
      } else if (state.event == AuthChangeEvent.signedIn) {
        final uid = state.session?.user.id;
        if (uid != null) {
          // Profil absent (nouveau compte Google pas encore complété) :
          // on ne remet pas à null un profil que l'app vient de créer.
          final profil = await _authService.getUserFromDatabase(uid);
          if (profil == null) {
            _marquerPret();
            return;
          }
          await _appliquerProfil(profil);
          notifyListeners();
        }
        _marquerPret();
      } else if (state.event == AuthChangeEvent.signedOut) {
        // Déconnexion : on réinitialise tout l'état utilisateur.
        _currentUser = null;
        _shopId = null;
        _sansBoutique = false;
        _verrouille = false;
        notifyListeners();
        _marquerPret();
      }
    });
  }

  /// Charge le profil métier (table users) d'un uid et l'applique.
  Future<void> _chargerProfil(String uid) async {
    // On va chercher le profil complet (nom, rôle, etc.) dans la
    // table users, car la session Supabase Auth ne contient que
    // les infos d'authentification (email, uid), pas le profil
    // métier de l'application.
    final profil = await _authService.getUserFromDatabase(uid);
    if (profil == null) {
      _currentUser = null;
      return;
    }
    await _appliquerProfil(profil);
  }

  /// Applique un profil chargé : refuse un compte bloqué, et pour un
  /// vendeur résout aussi l'id de sa boutique.
  Future<void> _appliquerProfil(UserModel profil) async {
    // Compte bloqué par un administrateur (ex. connexion Google, qui
    // ne passe pas par AuthService.signIn) : on déconnecte.
    if (profil.isBlocked) {
      _currentUser = null;
      _errorMessage = _parseError(Exception('compte_bloque'));
      await _authService.signOut();
      return;
    }
    _currentUser = profil;
    // Si c'est un vendeur, on résout aussi l'id de sa boutique
    // (nécessaire pour toutes les requêtes liées à sa boutique).
    if (profil.isSeller) {
      await _loadShopId(profil.id);
    }
  }

  void _marquerPret() {
    if (!_pret.isCompleted) _pret.complete();
  }

  /// Résout shops.id du vendeur connecté depuis shops.proprietaire_id.
  /// null tant que le vendeur n'a pas encore créé sa boutique.
  /// maybeSingle() est utilisé plutôt que single() car il est normal
  /// qu'aucune ligne n'existe encore (vendeur fraîchement inscrit sans
  /// boutique) — single() lèverait une exception dans ce cas, alors que
  /// maybeSingle() retourne simplement null.
  Future<void> _loadShopId(String ownerId) async {
    try {
      final row = await _supabase
          .from('shops')
          .select('id')
          .eq('proprietaire_id', ownerId)
          .maybeSingle();
      _shopId = row?['id'] as String?;
      _sansBoutique = _shopId == null;
    } catch (_) {
      // En cas d'erreur réseau/DB, on considère simplement qu'on ne
      // connaît pas encore l'id de la boutique plutôt que de planter.
      _shopId = null;
      _sansBoutique = false;
    }
  }

  /// À appeler après CreateShopScreen — la boutique vient d'être créée.
  /// Permet de rafraîchir _shopId sans devoir se déconnecter/reconnecter,
  /// juste après que le vendeur a terminé la création de sa boutique.
  Future<void> refreshShopId() async {
    if (_currentUser == null) return;
    await _loadShopId(_currentUser!.id);
    notifyListeners();
  }

  /// À appeler après modification du profil (nom, téléphone, adresse).
  /// Recharge le profil utilisateur complet depuis la base pour que
  /// l'UI reflète immédiatement les changements effectués par
  /// l'utilisateur sur son propre profil.
  Future<void> refreshCurrentUser() async {
    if (_currentUser == null) return;
    _currentUser = await _authService.getUserFromDatabase(_currentUser!.id);
    notifyListeners();
  }

  // ── Connexion ──
  /// Connecte un utilisateur avec email/mot de passe. Met à jour
  /// _currentUser et, si c'est un vendeur, résout aussi son shopId.
  /// Retourne true en cas de succès, false sinon (avec _errorMessage
  /// rempli pour expliquer l'échec à l'utilisateur).
  Future<bool> signIn(String email, String password) async {
    // Checklist production (point 09) : ignore un 2e appui pendant
    // qu'une connexion est déjà en cours.
    if (_isLoading) return false;
    _setLoading(true);
    _clearError();
    try {
      _currentUser = await _authService.signIn(email, password);
      if (_currentUser?.isSeller == true) {
        await _loadShopId(_currentUser!.id);
      }
      notifyListeners();
      return _currentUser != null;
    } catch (e) {
      // On journalise l'erreur brute en debug pour faciliter le
      // diagnostic, mais on affiche à l'utilisateur un message traduit
      // et compréhensible via _parseError.
      debugPrint('AuthProvider error: $e');
      _errorMessage = _parseError(e);
      notifyListeners();
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // ── Inscription Client ──
  /// Crée un nouveau compte client (role = 'customer') avec les
  /// informations fournies. Ne gère pas de boutique (uniquement pour
  /// les vendeurs, voir signUpVendeur).
  Future<bool> signUpClient({
    required String nom,
    required String telephone,
    required String adresse,
    required String email,
    required String password,
  }) async {
    if (_isLoading) return false; // checklist production, point 09
    _setLoading(true);
    _clearError();
    try {
      _currentUser = await _authService.signUp(
        email: email,
        password: password,
        userData: {
          'nom':       nom,
          'telephone': telephone,
          'adresse':   adresse,
          'role':      'customer',
        },
      );
      notifyListeners();
      return _currentUser != null;
    } catch (e) {
      debugPrint('AuthProvider error: $e');
      _errorMessage = _parseError(e);
      notifyListeners();
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // ── Inscription Vendeur ──
  /// Crée un nouveau compte vendeur (role = 'seller'). Les informations
  /// de la boutique (nom, description, code…) sont saisies une seule fois
  /// dans CreateShopScreen, qui génère le code boutique et l'enregistre
  /// aussi dans le profil (users.shop_code).
  Future<bool> signUpVendeur({
    required String nom,
    required String telephone,
    required String email,
    required String password,
  }) async {
    if (_isLoading) return false; // checklist production, point 09
    _setLoading(true);
    _clearError();
    try {
      _currentUser = await _authService.signUp(
        email: email,
        password: password,
        userData: {
          'nom':       nom,
          'telephone': telephone,
          'role':      'seller',
        },
      );
      notifyListeners();
      return _currentUser != null;
    } catch (e) {
      debugPrint('AuthProvider error: $e');
      _errorMessage = _parseError(e);
      notifyListeners();
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // ── Connexion Google ──
  /// Connexion avec Google. Sur téléphone, la fenêtre de choix du compte
  /// Google s'ouvre dans l'app (pas de navigateur). Résultat :
  ///  - [ResultatGoogle.connecte] : profil trouvé, utilisateur connecté ;
  ///  - [ResultatGoogle.profilACompleter] : premier passage avec ce compte
  ///    Google, il faut demander le téléphone (et l'adresse pour un
  ///    client) puis appeler [completerProfilGoogle] ;
  ///  - [ResultatGoogle.annule] : la personne a fermé la fenêtre Google ;
  ///  - [ResultatGoogle.erreur] : voir [errorMessage].
  Future<ResultatGoogle> signInWithGoogle() async {
    if (_isLoading) return ResultatGoogle.annule;
    _setLoading(true);
    _clearError();
    try {
      final user = await _authService.signInWithGoogle();
      // Web : la page se recharge après Google, l'écoute de session
      // (_initAuthListener) termine la connexion.
      if (user == null) return ResultatGoogle.annule;
      final profil = await _authService.getUserFromDatabase(user.id);
      if (profil == null) return ResultatGoogle.profilACompleter;
      await _appliquerProfil(profil);
      notifyListeners();
      if (_currentUser == null) return ResultatGoogle.erreur; // bloqué
      return ResultatGoogle.connecte;
    } catch (e) {
      if (e.toString().contains('google_annule')) return ResultatGoogle.annule;
      debugPrint('AuthProvider error: $e');
      _errorMessage = _parseError(e);
      notifyListeners();
      return ResultatGoogle.erreur;
    } finally {
      _setLoading(false);
    }
  }

  /// Premier passage avec Google : crée la ligne public.users (même id
  /// que le compte Supabase Auth) avec le nom et l'email venant de
  /// Google, plus le téléphone et l'adresse saisis dans l'app.
  Future<bool> completerProfilGoogle({
    required String role,
    required String telephone,
    String? adresse,
  }) async {
    if (_isLoading) return false;
    _setLoading(true);
    _clearError();
    try {
      _currentUser = await _authService.creerProfilGoogle(
        role: role,
        telephone: telephone,
        adresse: adresse,
      );
      if (_currentUser?.isSeller == true) {
        await _loadShopId(_currentUser!.id);
      }
      notifyListeners();
      return _currentUser != null;
    } catch (e) {
      debugPrint('AuthProvider error: $e');
      _errorMessage = _parseError(e);
      notifyListeners();
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // ── Changer mot de passe ──
  /// Met à jour le mot de passe de l'utilisateur actuellement connecté
  /// via l'API Supabase Auth (nécessite une session active valide).
  Future<void> updatePassword(String nouveauMotDePasse) async {
    await _supabase.auth.updateUser(
      UserAttributes(password: nouveauMotDePasse),
    );
  }

  // ── Déconnexion ──
  /// Déconnecte l'utilisateur courant et réinitialise l'état local.
  Future<void> signOut() async {
    // Retire le jeton push de ce téléphone AVANT de se déconnecter (la
    // suppression a besoin de la session à cause de RLS) : sinon ce
    // téléphone continuerait à recevoir les notifications de ce compte.
    await PushService.instance.retirerJeton();
    await _authService.signOut();
    _currentUser = null;
    _shopId = null;
    _sansBoutique = false;
    _verrouille = false;
    notifyListeners();
  }

  /// Génère code boutique — format MFL-2026-4892
  /// Construit un identifiant lisible et unique pour une boutique à
  /// partir de son nom : initiales des 3 premiers mots (majuscules) +
  /// année courante + un nombre "aléatoire" à 4 chiffres dérivé de
  /// l'horodatage courant (millisecondesDepuisEpoch modulo 9000, +1000
  /// pour garantir 4 chiffres entre 1000 et 9999). Ce n'est pas un vrai
  /// générateur cryptographique, mais suffisant pour un code lisible et
  /// très peu susceptible de collision dans ce contexte.
  String generateShopCode(String nomBoutique) {
    final mots = nomBoutique.trim().split(' ')
        .where((m) => m.isNotEmpty).toList();
    final initiales = mots.take(3).map((m) => m[0].toUpperCase()).join();
    final annee = DateTime.now().year;
    final random = (DateTime.now().millisecondsSinceEpoch % 9000) + 1000;
    return '$initiales-$annee-$random';
  }

  /// Met à jour l'état de chargement et notifie les listeners.
  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  /// Efface l'erreur courante sans notifier (utilisé en interne juste
  /// avant de lancer une nouvelle opération, pour repartir propre sans
  /// provoquer un rebuild inutile supplémentaire — le notifyListeners()
  /// de _setLoading juste après suffit à rafraîchir l'UI).
  void _clearError() => _errorMessage = null;

  /// Efface l'erreur courante ET notifie les listeners — version
  /// publique utilisable depuis l'UI (ex : après avoir affiché l'erreur
  /// dans une SnackBar, pour ne pas la réafficher au prochain rebuild).
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  /// Traduit une exception technique (souvent en anglais, venant de
  /// Supabase Auth) en message d'erreur clair et en français pour
  /// l'utilisateur final. Si aucun cas connu ne correspond, retourne un
  /// message générique plutôt que d'exposer le détail technique brut.
  String _parseError(dynamic e) {
    final msg = e.toString();
    if (msg.contains('google_pas_configure'))
      return traduire('La connexion Google n\'est pas encore configurée');
    if (msg.contains('compte_bloque'))
      return traduire('Votre compte a été bloqué par l\'administration CommercHaiti');
    if (msg.contains('Invalid login credentials'))
      return traduire('Email ou mot de passe incorrect');
    if (msg.contains('Email not confirmed'))
      return traduire('Confirmez votre email avant de vous connecter');
    if (msg.contains('User already registered'))
      return traduire('Un compte existe déjà avec cet email');
    if (msg.contains('Password should be at least'))
      return traduire('Mot de passe trop court — minimum 6 caractères');
    // Supabase Auth limite le nombre de tentatives (checklist
    // production, point 01) : message clair quand la limite est atteinte.
    if (msg.contains('rate limit') || msg.contains('over_request_rate_limit') ||
        msg.contains('429'))
      return traduire('Trop de tentatives. Patientez quelques minutes puis réessayez.');
    return messageErreur(e);
  }
}

/// Résultat de [AuthProvider.signInWithGoogle].
enum ResultatGoogle { connecte, profilACompleter, annule, erreur }
