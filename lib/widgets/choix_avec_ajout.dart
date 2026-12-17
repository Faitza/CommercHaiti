import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/normaliser.dart';
import '../l10n/traduction.dart';

/// Menu déroulant + "Ajouter" — multi-sélection
/// Path : lib/widgets/choix_avec_ajout.dart
///
/// Menu déroulant des `options` pas encore choisies ; choisir une option
/// l'ajoute tout de suite. En dessous, un champ pour écrire une valeur
/// qui n'est pas dans le menu, et le bouton "Ajouter". Les valeurs
/// choisies s'affichent en puces, chacune avec une croix pour la retirer.
///
/// Une valeur écrite qui existe déjà dans le menu (même sans accents ni
/// majuscules : "pwason" = "Pwasòn") prend l'orthographe du menu.
/// Utilisé pour les zones de livraison, les catégories et les
/// sous-catégories du formulaire boutique.
class ChoixAvecAjout extends StatefulWidget {
  final List<String> options;
  final List<String> selection;
  final ValueChanged<List<String>> onChanged;
  final bool isDark;
  /// Texte du menu déroulant (clé de traduction).
  final String libelleMenu;
  /// Texte du champ "autre valeur" (clé de traduction).
  final String libelleAutre;
  /// Message si la valeur est déjà choisie (clé de traduction).
  final String messageDeja;

  const ChoixAvecAjout({
    super.key,
    required this.options,
    required this.selection,
    required this.onChanged,
    required this.isDark,
    required this.libelleMenu,
    required this.libelleAutre,
    required this.messageDeja,
  });

  @override
  State<ChoixAvecAjout> createState() => _ChoixAvecAjoutState();
}

class _ChoixAvecAjoutState extends State<ChoixAvecAjout> {
  final _autreCtrl = TextEditingController();

  bool _dejaChoisie(String v) =>
      widget.selection.any((s) => Normaliser.meme(s, v));

  void _ajouter(String texte) {
    if (texte.trim().length < 2) return;
    if (_dejaChoisie(texte)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(traduire(widget.messageDeja)),
        backgroundColor: const Color(0xFFE63946),
      ));
      return;
    }
    widget.onChanged([
      ...widget.selection,
      Normaliser.orthographe(texte, widget.options),
    ]);
  }

  @override
  void dispose() {
    _autreCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final restantes =
        widget.options.where((o) => !_dejaChoisie(o)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('${widget.libelleMenu}-${widget.selection.length}'
              '-${widget.options.length}'),
          isExpanded: true,
          decoration: InputDecoration(
              labelText: context.tr(widget.libelleMenu), isDense: true),
          items: restantes
              .map((o) =>
                  DropdownMenuItem(value: o, child: Text(context.tr(o))))
              .toList(),
          onChanged: (v) {
            if (v != null) _ajouter(v);
          },
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _autreCtrl,
              textCapitalization: TextCapitalization.words,
              maxLength: 60,
              decoration: InputDecoration(
                  labelText: context.tr(widget.libelleAutre),
                  counterText: '',
                  isDense: true),
              onSubmitted: (v) {
                _ajouter(v);
                _autreCtrl.clear();
              },
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () {
              _ajouter(_autreCtrl.text);
              _autreCtrl.clear();
            },
            child: Text(context.tr('Ajouter')),
          ),
        ]),
        if (widget.selection.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: widget.selection
                .map((v) => InputChip(
                      label: Text(context.tr(v)),
                      onDeleted: () => widget.onChanged(
                          widget.selection.where((e) => e != v).toList()),
                      backgroundColor: widget.isDark
                          ? AppColors.surface(widget.isDark)
                          : const Color(0xFFEEF3FB),
                    ))
                .toList(),
          ),
        ],
      ],
    );
  }
}
