import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/traduction.dart';

/// Déverrouillage de l'app par empreinte (ou visage / code du téléphone).
/// Path : lib/services/anprent_service.dart
///
/// Principe : la session Supabase reste gardée sur le téléphone. Quand
/// l'option est activée (Paramètres > Sécurité), l'app rouverte demande
/// l'empreinte avant d'afficher le compte (écran /verrou), au lieu de
/// laisser n'importe qui qui tient le téléphone entrer directement.
///
/// L'empreinte ne remplace pas le compte : après une déconnexion
/// volontaire, il faut se reconnecter (email ou Google), puis l'empreinte
/// resservira aux ouvertures suivantes.
class AnprentService {
  AnprentService._();

  static const _cle = 'anprent_aktif';
  static final LocalAuthentication _auth = LocalAuthentication();

  /// Le téléphone sait-il vérifier une empreinte, un visage ou un code ?
  static Future<bool> disponible() async {
    if (kIsWeb) return false;
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// L'utilisateur a-t-il activé le déverrouillage sur ce téléphone ?
  static Future<bool> estActive() async {
    if (kIsWeb) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_cle) ?? false;
  }

  static Future<void> activer(bool valeur) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_cle, valeur);
  }

  /// Affiche la fenêtre du téléphone (empreinte, visage ou code de
  /// l'écran de verrouillage en secours). true si c'est bien la personne.
  static Future<bool> verifier() async {
    try {
      return await _auth.authenticate(
        localizedReason: traduire('Confirmez que c\'est bien vous pour ouvrir CommercHaiti'),
        // Si l'app passe en arrière-plan pendant la vérification, la
        // fenêtre revient au retour au lieu d'échouer.
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
