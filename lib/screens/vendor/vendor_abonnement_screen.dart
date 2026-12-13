import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../constants/app_colors.dart';
import '../../l10n/traduction.dart';
import '../../providers/theme_provider.dart';

/// Abonnement de la boutique (vendeur).
/// Path : lib/screens/vendor/vendor_abonnement_screen.dart
///
/// Chaque boutique paie un abonnement mensuel à CommercHaiti (prix en
/// dollars US, montré aussi en gourdes selon le taux fixé par l'admin).
/// Le vendeur envoie l'argent (MonCash, NatCash, banque ou espèces),
/// saisit la référence ici, et un admin confirme dans le site admin : la
/// date de fin d'abonnement est alors prolongée.
/// Voir supabase/migration_abonnement.sql.
class VendorAbonnementScreen extends StatefulWidget {
  const VendorAbonnementScreen({super.key});

  @override
  State<VendorAbonnementScreen> createState() => _VendorAbonnementScreenState();
}

/// Libellés des modes de paiement (valeurs stockées en base).
const Map<String, String> kModesPaiementAbonnement = {
  'moncash': 'MonCash',
  'natcash': 'NatCash',
  'banque': 'Virement bancaire',
  'especes': 'Espèces',
};

/// Date au format jj/mm/aaaa.
String dateCourte(DateTime d) {
  final l = d.toLocal();
  String deux(int n) => n.toString().padLeft(2, '0');
  return '${deux(l.day)}/${deux(l.month)}/${l.year}';
}

/// Nombre avec des espaces entre les milliers (ex : 2 620).
String nombreLisible(num n) {
  final s = n.round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(' ');
    buf.write(s[i]);
  }
  return buf.toString();
}

/// Prix en dollars : « 20 » ou « 19,50 ».
String dollars(num n) =>
    n == n.roundToDouble() ? n.round().toString() : n.toStringAsFixed(2).replaceAll('.', ',');

class _VendorAbonnementScreenState extends State<VendorAbonnementScreen> {
  final _supabase = Supabase.instance.client;
  final _referenceCtrl = TextEditingController();

  Map<String, dynamic>? _abo;
  List<Map<String, dynamic>> _paiements = [];
  bool _isLoading = true;
  bool _envoi = false;
  String? _erreur;

  int _mois = 1;
  String _mode = 'moncash';

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void dispose() {
    _referenceCtrl.dispose();
    super.dispose();
  }

  Future<void> _charger() async {
    try {
      final abo = await _supabase.rpc('mon_abonnement');
      List<Map<String, dynamic>> paiements = [];
      if (abo != null) {
        final rows = await _supabase
            .from('paiements_abonnement')
            .select()
            .eq('shop_id', abo['shop_id'])
            .order('created_at', ascending: false)
            .limit(24);
        paiements = List<Map<String, dynamic>>.from(rows);
      }
      if (!mounted) return;
      setState(() {
        _abo = abo == null ? null : Map<String, dynamic>.from(abo);
        _paiements = paiements;
        _isLoading = false;
        _erreur = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _erreur = 'Chargement impossible. Réessayez.';
      });
    }
  }

  bool get _paiementEnAttente =>
      _paiements.any((p) => p['statut'] == 'en_attente');

  Future<void> _envoyer() async {
    final reference = _referenceCtrl.text.trim();
    if (reference.length < 4) {
      _snack(traduire('Saisissez le numéro de transaction (au moins 4 caractères).'));
      return;
    }
    setState(() => _envoi = true);
    try {
      await _supabase.rpc('declarer_paiement_abonnement', params: {
        'p_mois': _mois,
        'p_mode': _mode,
        'p_reference': reference,
      });
      _referenceCtrl.clear();
      _snack(traduire('Paiement envoyé. Un administrateur va le vérifier.'),
          succes: true);
      await _charger();
    } on PostgrestException catch (e) {
      _snack(traduire(e.message.contains('paiement_deja_en_attente')
          ? 'Un paiement est déjà en attente de vérification.'
          : 'Envoi impossible. Réessayez.'));
    } catch (_) {
      _snack(traduire('Envoi impossible. Réessayez.'));
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  void _snack(String message, {bool succes = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: succes ? AppColors.green : AppColors.red,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.watch<ThemeProvider>().isDarkMode;
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg(isDark),
      appBar: AppBar(title: Text(context.tr('Abonnement'))),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _erreur != null
              ? Center(child: Text(context.tr(_erreur!)))
              : _abo == null
                  ? Center(child: Text(context.tr('Aucune boutique trouvée.')))
                  : RefreshIndicator(
                      onRefresh: _charger,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                        children: [
                          _carteEtat(isDark),
                          const SizedBox(height: 16),
                          _cartePrix(isDark),
                          const SizedBox(height: 16),
                          _paiementEnAttente
                              ? _carteEnAttente(isDark)
                              : _formulaire(isDark),
                          if (_paiements.isNotEmpty) ...[
                            const SizedBox(height: 20),
                            Text(context.tr('Historique des paiements'),
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimaryFor(isDark))),
                            const SizedBox(height: 8),
                            ..._paiements.map((p) => _lignePaiement(p, isDark)),
                          ],
                        ],
                      ),
                    ),
    );
  }

  Widget _carte(bool isDark, {required Widget child, Color? couleur}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: couleur ?? AppColors.surface(isDark),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.borderColor(isDark)),
        ),
        child: child,
      );

  Widget _carteEtat(bool isDark) {
    final etat = _abo!['etat'] as String? ?? 'pas_commence';
    final fin = DateTime.tryParse(_abo!['abonnement_fin'] ?? '');
    final finGrace = DateTime.tryParse(_abo!['fin_grace'] ?? '');
    final jours = fin == null ? 0 : fin.difference(DateTime.now()).inDays;

    late final Color couleur;
    late final Color fond;
    late final IconData icone;
    late final String titre;
    late final String detail;
    switch (etat) {
      case 'actif':
        couleur = jours <= 7 ? AppColors.amberText : AppColors.green;
        fond = jours <= 7 ? AppColors.lightAmber : AppColors.lightGreen;
        icone = Icons.verified_outlined;
        titre = context.tr('Abonnement actif');
        detail = context.tr('Payé jusqu\'au {date} ({n} jours restants).',
            {'date': dateCourte(fin!), 'n': jours});
        break;
      case 'grace':
        couleur = AppColors.amberText;
        fond = AppColors.lightAmber;
        icone = Icons.warning_amber_rounded;
        titre = context.tr('Abonnement expiré');
        detail = _abo!['masquage_auto'] == true
            ? context.tr('Payez avant le {date}, sinon votre boutique sera cachée aux clients.',
                {'date': dateCourte(finGrace!)})
            : context.tr('Votre abonnement a expiré le {date}. Pensez à payer.',
                {'date': dateCourte(fin!)});
        break;
      case 'expire':
        couleur = AppColors.red;
        fond = AppColors.lightRed;
        icone = Icons.block;
        titre = context.tr('Abonnement expiré');
        detail = _abo!['masquage_auto'] == true
            ? context.tr('Votre boutique est cachée aux clients jusqu\'au paiement.')
            : context.tr('Votre abonnement a expiré le {date}. Pensez à payer.',
                {'date': dateCourte(fin!)});
        break;
      default:
        couleur = AppColors.navy;
        fond = AppColors.lightBlue;
        icone = Icons.hourglass_top;
        titre = context.tr('Période gratuite');
        detail = context.tr('Votre période gratuite commencera quand la boutique sera approuvée.');
    }

    return _carte(isDark,
        couleur: isDark ? null : fond,
        child: Row(children: [
          Icon(icone, color: couleur, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titre,
                  style: TextStyle(
                      color: couleur, fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 4),
              Text(detail,
                  style: TextStyle(
                      fontSize: 13, color: AppColors.textPrimaryFor(isDark))),
            ]),
          ),
        ]));
  }

  Widget _cartePrix(bool isDark) {
    final prixUsd = (_abo!['prix_usd'] as num?) ?? 20;
    final prixHtg = (_abo!['prix_htg'] as num?) ?? 0;
    final taux = (_abo!['taux_htg'] as num?) ?? 0;
    final comptes = <List<String>>[
      if ((_abo!['moncash_numero'] ?? '').toString().trim().isNotEmpty)
        ['MonCash', _abo!['moncash_numero']],
      if ((_abo!['natcash_numero'] ?? '').toString().trim().isNotEmpty)
        ['NatCash', _abo!['natcash_numero']],
      if ((_abo!['banque_infos'] ?? '').toString().trim().isNotEmpty)
        [traduire('Banque'), _abo!['banque_infos']],
    ];

    return _carte(isDark,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('{usd} \$ US / mois', {'usd': dollars(prixUsd)}),
              style: const TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.navy)),
          Text(
              context.tr('environ {htg} HTG (taux : 1 \$ = {taux} HTG)',
                  {'htg': nombreLisible(prixHtg), 'taux': dollars(taux)}),
              style: TextStyle(color: AppColors.textSecondaryFor(isDark), fontSize: 13)),
          const SizedBox(height: 12),
          Text(context.tr('Où envoyer le paiement'),
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimaryFor(isDark))),
          const SizedBox(height: 6),
          if (comptes.isEmpty)
            Text(context.tr('Contactez CommercHaiti pour savoir où payer.'),
                style: TextStyle(color: AppColors.textSecondaryFor(isDark)))
          else
            ...comptes.map((c) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                        width: 80,
                        child: Text(c[0],
                            style: TextStyle(color: AppColors.textSecondaryFor(isDark)))),
                    Expanded(
                        child: SelectableText(c[1],
                            style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimaryFor(isDark)))),
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: c[1]));
                        _snack(traduire('Copié'), succes: true);
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.copy, size: 16, color: AppColors.navy),
                      ),
                    ),
                  ]),
                )),
        ]));
  }

  Widget _carteEnAttente(bool isDark) {
    final p = _paiements.firstWhere((p) => p['statut'] == 'en_attente');
    return _carte(isDark,
        couleur: isDark ? null : AppColors.lightBlue,
        child: Row(children: [
          const Icon(Icons.hourglass_top, color: AppColors.navy),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              context.tr('Paiement de {n} mois (référence {ref}) en attente de vérification par CommercHaiti.',
                  {'n': p['mois'], 'ref': p['reference']}),
              style: TextStyle(color: AppColors.textPrimaryFor(isDark)),
            ),
          ),
        ]));
  }

  Widget _formulaire(bool isDark) {
    final prixUsd = (_abo!['prix_usd'] as num?) ?? 20;
    final taux = (_abo!['taux_htg'] as num?) ?? 0;
    final totalUsd = prixUsd * _mois;
    final totalHtg = (prixUsd * _mois * taux).round();

    return _carte(isDark,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('J\'ai payé'),
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: AppColors.textPrimaryFor(isDark))),
          const SizedBox(height: 10),
          Text(context.tr('Nombre de mois'),
              style: TextStyle(color: AppColors.textSecondaryFor(isDark), fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [1, 3, 6, 12]
                .map((m) => ChoiceChip(
                      label: Text(context.tr('{n} mois', {'n': m})),
                      selected: _mois == m,
                      onSelected: (_) => setState(() => _mois = m),
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
          Text(context.tr('Mode de paiement'),
              style: TextStyle(color: AppColors.textSecondaryFor(isDark), fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: kModesPaiementAbonnement.entries
                .map((e) => ChoiceChip(
                      label: Text(context.tr(e.value)),
                      selected: _mode == e.key,
                      onSelected: (_) => setState(() => _mode = e.key),
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _referenceCtrl,
            decoration: InputDecoration(
              labelText: _mode == 'especes'
                  ? context.tr('Numéro du reçu')
                  : context.tr('Numéro de transaction'),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            context.tr('Total : {usd} \$ US (environ {htg} HTG)',
                {'usd': dollars(totalUsd), 'htg': nombreLisible(totalHtg)}),
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimaryFor(isDark)),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.navy,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: _envoi ? null : _envoyer,
              child: _envoi
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(context.tr('Envoyer le paiement')),
            ),
          ),
        ]));
  }

  Widget _lignePaiement(Map<String, dynamic> p, bool isDark) {
    final statut = p['statut'] as String? ?? '';
    final (couleur, libelle) = switch (statut) {
      'confirme' => (AppColors.green, context.tr('Confirmé')),
      'refuse' => (AppColors.red, context.tr('Refusé')),
      _ => (AppColors.amberText, context.tr('En attente')),
    };
    final date = DateTime.tryParse(p['created_at'] ?? '');
    final note = (p['note_admin'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              context.tr('{n} mois · {usd} \$ US · {mode}', {
                'n': p['mois'],
                'usd': dollars((p['montant_usd'] as num?) ?? 0),
                'mode': context.tr(kModesPaiementAbonnement[p['mode']] ?? p['mode'] ?? ''),
              }),
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimaryFor(isDark)),
            ),
          ),
          Text(libelle,
              style: TextStyle(color: couleur, fontWeight: FontWeight.w700, fontSize: 12)),
        ]),
        const SizedBox(height: 2),
        Text(
          '${date == null ? '' : dateCourte(date)} · ${context.tr('Réf. {ref}', {'ref': p['reference']})}',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondaryFor(isDark)),
        ),
        if (note.isNotEmpty)
          Text(context.tr('Note : {note}', {'note': note}),
              style: TextStyle(fontSize: 12, color: AppColors.textSecondaryFor(isDark))),
      ]),
    );
  }
}
