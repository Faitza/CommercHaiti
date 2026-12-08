-- ============================================================
-- Deskripsyon pwodui / Description des produits
-- Ajoute la colonne products.description (texte libre du vendeur),
-- affichée sur la fiche détail du produit.
-- Sans danger : peut être relancé (if not exists), aucune donnée
-- existante n'est modifiée (les produits existants ont '').
-- Ordre au lancement : n'importe où après schema.sql.
-- ============================================================

alter table public.products
  add column if not exists description text not null default '';
