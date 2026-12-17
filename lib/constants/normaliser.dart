/// Comparaison de textes saisis à la main
/// Path : lib/constants/normaliser.dart
///
/// "Pwasòn", "pwason" et "  PWASON " donnent la même clé : minuscules,
/// sans accents, espaces en trop retirés. Même règle que la fonction SQL
/// public.cle_valeur() (supabase/migration_valeurs_partagees.sql).
class Normaliser {
  Normaliser._();

  static const _avec = 'àâäáãåèéêëìíîïòóôöõùúûüçñÿý';
  static const _sans = 'aaaaaaeeeeiiiiooooouuuucnyy';

  static String cle(String texte) {
    final buf = StringBuffer();
    for (final c in texte.trim().toLowerCase().split('')) {
      final i = _avec.indexOf(c);
      buf.write(i >= 0 ? _sans[i] : c);
    }
    return buf.toString().replaceAll(RegExp(r'\s+'), ' ');
  }

  static bool meme(String a, String b) => cle(a) == cle(b);

  /// Ajoute à `liste` les valeurs de `autres` qui n'y sont pas déjà
  /// (même clé), en gardant l'ordre et l'orthographe de `liste`.
  static List<String> fusionner(List<String> liste, Iterable<String> autres) {
    final cles = liste.map(cle).toSet();
    final res = [...liste];
    for (final v in autres) {
      if (cles.add(cle(v))) res.add(v);
    }
    return res;
  }

  /// Valeur de `liste` qui a la même clé que `texte`, sinon `texte`
  /// nettoyé (espaces en trop retirés).
  static String orthographe(String texte, Iterable<String> liste) {
    for (final v in liste) {
      if (meme(v, texte)) return v;
    }
    return texte.trim().replaceAll(RegExp(r'\s+'), ' ');
  }
}
