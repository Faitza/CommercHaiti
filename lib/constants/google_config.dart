// Identifiants Google pour « Continuer avec Google ».
// Path : lib/constants/google_config.dart
//
// Ces identifiants ne sont PAS secrets (ils sont visibles dans toute
// app publiée), ils peuvent donc rester dans le code.
//
// Où les trouver : Google Cloud Console > APIs et services >
// Identifiants (voir docs/connexion-google-anprent.md).
//
// Tant que [kGoogleWebClientId] est vide, le bouton Google affiche
// « La connexion Google n'est pas encore configurée » au lieu de planter.

/// ID client OAuth de type « Application Web » (se termine par
/// .apps.googleusercontent.com). Le même ID est collé dans Supabase :
/// Authentication > Sign In / Providers > Google > Client IDs.
const String kGoogleWebClientId = '';

/// ID client OAuth de type « iOS » (seulement pour une version iPhone).
const String kGoogleIosClientId = '';
