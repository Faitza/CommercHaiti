-- ════════════════════════════════════════════════════════════════
-- Migration — zones, catégories et sous-catégories ajoutées par les
-- vendeurs, proposées aux autres vendeurs (feature/valeurs-partagees-vendeurs)
--
-- Dans le formulaire boutique, le vendeur choisit ses zones de
-- livraison, ses catégories et ses sous-catégories dans des menus
-- déroulants, et peut écrire une valeur qui n'y est pas. Chaque valeur
-- écrite à la main est rangée ici (une ligne par vendeur et par valeur),
-- puis apparaît dans les menus déroulants des autres vendeurs.
--
-- Doublons : "Pwasòn", "pwason" et "  PWASON " donnent la même clé
-- (minuscules, sans accents, espaces réduits) et comptent pour UNE
-- seule valeur. L'orthographe affichée est celle du premier vendeur.
--
-- Ajoute aussi shops.sous_categories : sous-catégories choisies par la
-- boutique, rangées par catégorie : {"Alimentation": ["Fruits", "Pwason"]}.
--
-- Ordre de lancement : APRÈS migration_categories.sql et
-- migration_frais_livraison.sql (et après admin_migration.sql, pour
-- is_admin()). À exécuter UNE fois dans Supabase → SQL Editor (peut
-- être relancé sans risque).
-- ════════════════════════════════════════════════════════════════

-- 1. Sous-catégories de la boutique ---------------------------------
alter table public.shops
  add column if not exists sous_categories jsonb not null default '{}'::jsonb;

-- 2. Clé de comparaison ----------------------------------------------
-- Même règle que Normaliser.cle() dans l'app (lib/constants/normaliser.dart).
create or replace function public.cle_valeur(p text)
returns text
language sql
immutable
as $$
  select regexp_replace(
           translate(lower(trim(coalesce(p, ''))),
             'àâäáãåèéêëìíîïòóôöõùúûüçñÿý',
             'aaaaaaeeeeiiiiooooouuuucnyy'),
           '\s+', ' ', 'g');
$$;

-- 3. Valeurs ajoutées ------------------------------------------------
create table if not exists public.valeurs_ajoutees (
  id          bigint generated always as identity primary key,
  -- 'zone', 'categorie' ou 'sous_categorie'
  type        text not null check (type in ('zone', 'categorie', 'sous_categorie')),
  -- Catégorie mère d'une sous-catégorie ('' pour une zone ou une catégorie).
  parent      text not null default '',
  valeur      text not null check (length(trim(valeur)) between 2 and 60),
  cle         text generated always as (public.cle_valeur(valeur)) stored,
  cle_parent  text generated always as (public.cle_valeur(parent)) stored,
  vendeur_id  uuid not null default auth.uid()
                references auth.users(id) on delete cascade,
  created_at  timestamptz not null default now(),
  unique (type, cle_parent, cle, vendeur_id)
);

alter table public.valeurs_ajoutees enable row level security;

-- Un vendeur n'écrit que ses propres lignes. Personne ne lit la table
-- directement (les autres vendeurs passent par valeurs_proposees(),
-- qui ne montre pas qui a ajouté quoi). L'admin peut lire et supprimer.
drop policy if exists valeurs_ajoutees_insert_soi on public.valeurs_ajoutees;
create policy valeurs_ajoutees_insert_soi on public.valeurs_ajoutees
  for insert to authenticated
  with check (vendeur_id = auth.uid());

drop policy if exists valeurs_ajoutees_admin on public.valeurs_ajoutees;
create policy valeurs_ajoutees_admin on public.valeurs_ajoutees
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- 4. Valeurs proposées aux vendeurs --------------------------------
-- Une valeur est proposée dès que `p_min_vendeurs` vendeurs différents
-- l'ont ajoutée (1 = tout de suite). L'app envoie ce seuil
-- (ValeursPartageesService.seuilVendeurs).
create or replace function public.valeurs_proposees(p_min_vendeurs int default 1)
returns table (type text, parent text, valeur text, nb_vendeurs int)
language sql
stable
security definer
set search_path = public
as $$
  select distinct on (v.type, v.cle_parent, v.cle)
         v.type,
         -- Orthographe du parent : celle du premier vendeur aussi.
         v.parent,
         v.valeur,
         (select count(distinct v2.vendeur_id)::int
            from public.valeurs_ajoutees v2
           where v2.type = v.type and v2.cle_parent = v.cle_parent
             and v2.cle = v.cle) as nb_vendeurs
    from public.valeurs_ajoutees v
   where (select count(distinct v3.vendeur_id)
            from public.valeurs_ajoutees v3
           where v3.type = v.type and v3.cle_parent = v.cle_parent
             and v3.cle = v.cle) >= greatest(p_min_vendeurs, 1)
   order by v.type, v.cle_parent, v.cle, v.created_at;
$$;

revoke all on function public.valeurs_proposees(int) from public, anon;
grant execute on function public.valeurs_proposees(int) to authenticated;

notify pgrst, 'reload schema';
