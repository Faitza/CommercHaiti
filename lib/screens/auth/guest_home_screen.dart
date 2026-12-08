import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/theme_provider.dart';
import '../../constants/app_colors.dart';
import '../../l10n/traduction.dart';
import '../client/client_home_screen.dart';

/// Accueil Visiteur — Faitza COLAS
/// Branch : feature/auth-roles
/// Path : lib/screens/auth/guest_home_screen.dart
/// Visiteur peut naviguer librement (BF-010) — bottom sheet à panier/commande (BF-011)
///
/// Akèy vizitè a se menm ekran ak akèy kliyan konekte a
/// (ClientHomeScreen an mòd vizitè) : menm tèt, menm pwomo, menm pwodui
/// popilè sou 2 kolòn ak chips kategori, menm boutik. Sèl diferans :
/// panye, kòmand ak favori louvri fèy enskripsyon an pi ba a.
/// L'accueil visiteur réutilise ClientHomeScreen en mode visiteur : tout
/// est identique, seuls panier, commandes et favoris demandent un compte.
// Écran d'accueil pour les visiteurs non connectés (mode "guest"). Permet
// de parcourir les produits et boutiques sans créer de compte (règle
// métier BF-010, voir aussi la liste `guestAllowed` dans
// lib/router/app_router.dart). Dès qu'un visiteur tente une action
// nécessitant un compte (panier, commande, favoris...), on lui affiche une
// invite d'inscription (BF-011) plutôt que de bloquer silencieusement.
class GuestHomeScreen extends StatelessWidget {
  const GuestHomeScreen({super.key});

  /// Affiche bottom sheet d'inscription quand visiteur tente d'acheter
  // Bottom sheet réutilisable (méthode statique) appelée depuis plusieurs
  // endroits de l'écran (icône favori, navigation panier/commande...) dès
  // qu'une action réservée aux comptes enregistrés est déclenchée par un
  // visiteur. Propose de s'inscrire, de se connecter, ou de continuer à
  // naviguer sans compte.
  static void showInscriptionSheet(BuildContext context) {
    // `read` (et non `watch`) : appelé depuis un callback (onTap), pas
    // pendant un build — `watch` lèverait une erreur hors build.
    final isDark = context.read<ThemeProvider>().isDarkMode;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Petite barre grise décorative (indique visuellement que la
            // feuille peut être glissée/fermée).
            Container(
              width: 40, height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: AppColors.borderColor(isDark),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Text(
              ctx.tr('Créez un compte pour commander'),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.accentFor(isDark),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              ctx.tr('Inscrivez-vous pour passer commande et suivre vos livraisons.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondaryFor(isDark)),
            ),
            const SizedBox(height: 24),
            // Bouton principal : ferme la feuille puis envoie vers le
            // choix de rôle (point d'entrée de l'inscription).
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D2B5E),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  Navigator.pop(context);
                  context.go('/role-selection');
                },
                child: Text(ctx.tr('S\'inscrire'),
                    style: const TextStyle(color: Colors.white, fontSize: 15)),
              ),
            ),
            const SizedBox(height: 12),
            // Bouton secondaire "Se connecter" — mène aussi vers
            // /role-selection (l'écran d'authentification gère ensuite les
            // deux cas via ses onglets Connexion/Inscription).
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.accentFor(isDark)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  Navigator.pop(context);
                  context.go('/role-selection');
                },
                child: Text(ctx.tr('Se connecter'),
                    style: TextStyle(
                        color: AppColors.accentFor(isDark), fontSize: 15)),
              ),
            ),
            const SizedBox(height: 12),
            // Permet simplement de fermer la feuille et de continuer à
            // naviguer en mode visiteur, sans forcer l'inscription.
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                ctx.tr('Continuer à naviguer'),
                style: TextStyle(color: AppColors.textSecondaryFor(isDark)),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      const ClientHomeScreen(visiteur: true);
}
