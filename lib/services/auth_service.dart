import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/google_config.dart';
import '../models/user_model.dart';

/// Service authentification Supabase — Falexson MERCIVAL
/// Branch : feature/firebase-core
/// Path : lib/services/auth_service.dart
///
/// Encapsule toutes les opérations Supabase Auth (connexion, inscription,
/// OAuth Google, déconnexion) et fait le lien avec la table `users` : dans
/// Supabase, `auth.users` (géré par le système d'authentification, contient
/// email/mot de passe hashé) est SÉPARÉ de notre table applicative
/// `public.users` (contient nom, téléphone, rôle, etc.) — les deux
/// partagent le même id (uid), ce qui permet de les relier.
class AuthService {
  final _supabase = Supabase.instance.client;

  /// Connecte un utilisateur avec email + mot de passe via
  /// `signInWithPassword`. En cas de succès, va chercher le profil complet
  /// dans la table `users` (nom, rôle, etc.) car `response.user` ne
  /// contient que les infos d'authentification (email, id...), pas les
  /// données métier. Retourne `null` si Supabase n'a pas renvoyé
  /// d'utilisateur ; lève une Exception avec un message lisible si
  /// Supabase Auth rejette la tentative (ex. mauvais mot de passe).
  // ── Connexion email/mot de passe ──
  Future<UserModel?> signIn(String email, String password) async {
    try {
      final response = await _supabase.auth.signInWithPassword(
        email: email,
        password: password,
      );
      if (response.user == null) return null;
      final user = await getUserFromDatabase(response.user!.id);
      // Compte bloqué par un administrateur : on referme aussitôt la
      // session et on remonte un code stable traduit par AuthProvider.
      if (user?.isBlocked == true) {
        await _supabase.auth.signOut();
        throw Exception('compte_bloque');
      }
      return user;
    } on AuthException catch (e) {
      throw Exception(e.message);
    }
  }

  /// Crée un nouveau compte : d'abord dans Supabase Auth (`signUp` crée
  /// l'entrée dans `auth.users` avec email/mot de passe), puis insère le
  /// profil applicatif correspondant dans `public.users` avec le MÊME id
  /// (`uid`) que l'utilisateur Auth généré — c'est ce qui relie les deux
  /// tables. `userData` contient les champs saisis dans le formulaire
  /// d'inscription (nom, téléphone, adresse, rôle, code boutique
  /// éventuel) ; `role` a une valeur par défaut 'customer' si absente.
  // ── Inscription ──
  Future<UserModel?> signUp({
    required String email,
    required String password,
    required Map<String, dynamic> userData,
  }) async {
    try {
      final response = await _supabase.auth.signUp(
        email: email,
        password: password,
      );
      if (response.user == null) return null;
      final uid = response.user!.id;

      await _supabase.from('users').insert({
        'id':        uid,
        'nom':       userData['nom'],
        'telephone': userData['telephone'],
        'email':     email,
        'role':      userData['role'] ?? 'customer',
        'adresse':   userData['adresse'],
        'shop_code': userData['shop_code'],
        'created_at': DateTime.now().toIso8601String(),
      });

      return await getUserFromDatabase(uid);
    } on AuthException catch (e) {
      throw Exception(e.message);
    }
  }

  // ── Connexion Google ──
  /// Connexion Google.
  ///
  /// Téléphone (Android/iOS) : google_sign_in ouvre la fenêtre de choix
  /// du compte Google DANS l'app, puis le jeton d'identité Google est
  /// donné à Supabase (`signInWithIdToken`), qui crée ou retrouve le
  /// compte. Retourne l'utilisateur Supabase Auth connecté.
  ///
  /// Web : redirection classique vers Google (`signInWithOAuth`) ; la
  /// page se recharge ensuite, donc cette méthode retourne null et c'est
  /// l'écoute de session d'AuthProvider qui termine la connexion.
  ///
  /// Les identifiants Google sont dans lib/constants/google_config.dart.
  Future<User?> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        await _supabase.auth.signInWithOAuth(OAuthProvider.google);
        return null;
      }
      final iosClientId =
          defaultTargetPlatform == TargetPlatform.iOS ? kGoogleIosClientId : '';
      if (kGoogleWebClientId.isEmpty ||
          (defaultTargetPlatform == TargetPlatform.iOS && iosClientId.isEmpty)) {
        throw Exception('google_pas_configure');
      }
      final google = GoogleSignIn.instance;
      if (!_googleInitialise) {
        await google.initialize(
          // ID client « Application Web » : c'est le même que celui
          // collé dans Supabase (Authentication > Providers > Google).
          serverClientId: kGoogleWebClientId,
          clientId: iosClientId.isEmpty ? null : iosClientId,
        );
        _googleInitialise = true;
      }
      final GoogleSignInAccount compte;
      try {
        compte = await google.authenticate();
      } on GoogleSignInException catch (e) {
        if (e.code == GoogleSignInExceptionCode.canceled ||
            e.code == GoogleSignInExceptionCode.interrupted) {
          throw Exception('google_annule');
        }
        rethrow;
      }
      final idToken = compte.authentication.idToken;
      if (idToken == null) throw Exception('google_pas_de_jeton');
      final response = await _supabase.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      );
      return response.user;
    } on AuthException catch (e) {
      throw Exception(e.message);
    }
  }

  bool _googleInitialise = false;

  /// Premier passage avec Google : crée le profil applicatif
  /// (public.users) du compte Supabase Auth connecté. Le nom et l'email
  /// viennent de Google ; le téléphone (et l'adresse pour un client)
  /// sont saisis dans l'app.
  Future<UserModel?> creerProfilGoogle({
    required String role,
    required String telephone,
    String? adresse,
  }) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return null;
    final meta = user.userMetadata ?? const {};
    final nom = (meta['full_name'] ?? meta['name'] ?? '').toString().trim();
    await _supabase.from('users').insert({
      'id':        user.id,
      'nom':       nom.isNotEmpty ? nom : (user.email ?? '').split('@').first,
      'telephone': telephone,
      'email':     user.email,
      'role':      role,
      'adresse':   adresse,
      'created_at': DateTime.now().toIso8601String(),
    });
    return await getUserFromDatabase(user.id);
  }

  /// Déconnecte l'utilisateur courant (invalide sa session Supabase Auth).
  // ── Déconnexion ──
  Future<void> signOut() async {
    await _supabase.auth.signOut();
    // Oublie aussi le compte Google choisi, pour que la prochaine
    // connexion Google propose à nouveau la liste des comptes.
    if (_googleInitialise) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
  }

  /// Récupère le profil applicatif (table `users`) correspondant à un uid
  /// Supabase Auth. Retourne `null` si aucune ligne ne correspond (ex.
  /// profil pas encore créé) plutôt que de laisser l'exception remonter.
  // ── Récupérer utilisateur depuis base de données ──
  Future<UserModel?> getUserFromDatabase(String uid) async {
    try {
      final data = await _supabase
          .from('users')
          .select()
          .eq('id', uid)
          .single();
      return UserModel.fromMap(data);
    } catch (e) {
      return null;
    }
  }

  /// Flux (Stream) réactif qui émet un événement à chaque changement d'état
  /// d'authentification (connexion, déconnexion, rafraîchissement de
  /// token...). Permet à l'UI (ex. AuthProvider) de réagir automatiquement
  /// sans avoir à vérifier manuellement l'état de connexion en boucle.
  // ── Écouter changements auth ──
  Stream<AuthState> get authStateChanges =>
      _supabase.auth.onAuthStateChange;

  /// Raccourci vers l'utilisateur Supabase Auth actuellement connecté
  /// (ou `null` si personne n'est connecté) — lecture synchrone de l'état
  /// courant, sans requête réseau.
  // ── Utilisateur connecté actuellement ──
  User? get currentUser => _supabase.auth.currentUser;
}