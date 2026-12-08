-- ════════════════════════════════════════════════════════════════
-- Migration — abonnement mensuel des boutiques (feature/abonnement-boutik)
--
-- Chaque boutique paie un abonnement à CommercHaiti (20 $ US / mois par
-- défaut, affiché aussi en HTG selon un taux que l'admin peut changer).
-- Pas d'API : le vendeur envoie l'argent par MonCash, NatCash, virement
-- bancaire ou en espèces, saisit la référence dans l'app, et un admin
-- confirme le paiement dans le site admin. La confirmation prolonge la
-- date de fin d'abonnement de la boutique.
--
-- Période gratuite : elle commence quand l'admin APPROUVE la boutique
-- (2 mois par défaut, modifiable). Les boutiques déjà approuvées au
-- moment de cette migration reçoivent elles aussi cette période gratuite
-- à partir d'aujourd'hui.
--
-- Après la date de fin + quelques jours de grâce (5 par défaut), la
-- boutique et ses produits sont cachés aux clients et on ne peut plus y
-- commander, jusqu'au paiement. L'admin peut couper ce masquage
-- automatique dans les paramètres.
--
-- PRÉREQUIS : admin_migration.sql (dépôt CommercHaiti-admin) et
-- migration_admin_moderation.sql. Sur la base de production, exécuter
-- aussi AVANT ce fichier kache_boutik_poko_apwouve.sql : sans lui, les
-- anciennes politiques « tout le monde voit tout » restent actives et le
-- masquage ne cache rien.
--
-- ATTENTION : ce fichier redéfinit boutique_visible(). Si on relance
-- plus tard migration_admin_moderation.sql ou kache_boutik_poko_apwouve
-- .sql, relancer ce fichier après.
--
-- À exécuter dans Supabase → SQL Editor (peut être relancé).
-- ════════════════════════════════════════════════════════════════

-- ─── 1. Paramètres (une seule ligne, modifiable par l'admin) ────
create table if not exists public.parametres_abonnement (
  id              smallint primary key default 1 check (id = 1),
  prix_usd        numeric(10,2) not null default 20 check (prix_usd >= 0),
  taux_htg        numeric(10,2) not null default 131 check (taux_htg > 0),
  mois_gratuits   int not null default 2 check (mois_gratuits between 0 and 12),
  jours_grace     int not null default 5 check (jours_grace between 0 and 60),
  masquage_auto   boolean not null default true,
  moncash_numero  text,
  natcash_numero  text,
  banque_infos    text,
  updated_at      timestamptz not null default now()
);
insert into public.parametres_abonnement (id) values (1) on conflict (id) do nothing;

alter table public.parametres_abonnement enable row level security;

drop policy if exists "param_abonnement_select" on public.parametres_abonnement;
create policy "param_abonnement_select" on public.parametres_abonnement
  for select to authenticated using (true);
drop policy if exists "param_abonnement_update_admin" on public.parametres_abonnement;
create policy "param_abonnement_update_admin" on public.parametres_abonnement
  for update using (public.is_admin());

-- ─── 2. Date de fin d'abonnement de chaque boutique ─────────────
-- null = période gratuite pas encore commencée (boutique pas encore
-- approuvée).
alter table public.shops
  add column if not exists abonnement_fin timestamptz;

-- Boutiques déjà approuvées : période gratuite à partir d'aujourd'hui.
update public.shops s
   set abonnement_fin = now() + make_interval(months => p.mois_gratuits)
  from public.parametres_abonnement p
 where s.abonnement_fin is null
   and s.statut_validation = 'approuvee';

-- ─── 3. Paiements déclarés par les vendeurs ─────────────────────
create table if not exists public.paiements_abonnement (
  id             uuid primary key default gen_random_uuid(),
  shop_id        uuid not null references public.shops(id) on delete cascade,
  vendeur_id     uuid not null references auth.users(id),
  mois           int not null check (mois between 1 and 12),
  montant_usd    numeric(10,2) not null,
  taux_htg       numeric(10,2) not null,
  montant_htg    numeric(12,2) not null,
  mode           text not null check (mode in ('moncash', 'natcash', 'banque', 'especes')),
  reference      text not null,
  statut         text not null default 'en_attente'
                   check (statut in ('en_attente', 'confirme', 'refuse')),
  note_admin     text,
  periode_debut  timestamptz,
  periode_fin    timestamptz,
  traite_par     uuid references auth.users(id),
  traite_le      timestamptz,
  created_at     timestamptz not null default now()
);
create index if not exists idx_paiements_abonnement_shop
  on public.paiements_abonnement(shop_id, created_at desc);
create index if not exists idx_paiements_abonnement_statut
  on public.paiements_abonnement(statut, created_at desc);

alter table public.paiements_abonnement enable row level security;

-- Lecture : le vendeur voit les paiements de sa boutique, l'admin tout.
-- Écriture : seulement par les fonctions ci-dessous (pas de policy
-- insert/update/delete).
drop policy if exists "paiements_abonnement_select" on public.paiements_abonnement;
create policy "paiements_abonnement_select" on public.paiements_abonnement
  for select using (
    public.is_admin()
    or exists (
      select 1 from public.shops s
      where s.id = shop_id and s.proprietaire_id = auth.uid()
    )
  );

-- ─── 4. Abonnement actif ? et visibilité de la boutique ─────────
create or replace function public.abonnement_boutique_actif(p_shop_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select not p.masquage_auto
        or s.abonnement_fin is null
        or s.abonnement_fin + make_interval(days => p.jours_grace) > now()
    from public.shops s, public.parametres_abonnement p
    where s.id = p_shop_id and p.id = 1
  ), true);
$$;

-- Même règle que migration_admin_moderation.sql + abonnement à jour.
-- Utilisée par les politiques de lecture (shops, products) et par le
-- trigger qui refuse une commande dans une boutique invisible.
create or replace function public.boutique_visible(p_shop_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.shops s
    where s.id = p_shop_id
      and s.statut_validation = 'approuvee'
      and not public.is_user_blocked(s.proprietaire_id)
      and public.abonnement_boutique_actif(s.id)
  );
$$;

-- ─── 5. Protection de abonnement_fin + début de la période gratuite ─
-- Seul un admin (ou le SQL Editor) peut changer abonnement_fin. Quand
-- une boutique est approuvée pour la première fois, la période gratuite
-- commence.
create or replace function public.gerer_abonnement_boutique()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin boolean := auth.uid() is null or public.is_admin();
  v_mois  int;
begin
  if tg_op = 'INSERT' then
    if not v_admin then
      new.abonnement_fin := null;
    end if;
  elsif new.abonnement_fin is distinct from old.abonnement_fin and not v_admin then
    raise exception 'Abonnement réservé aux admins';
  end if;

  -- À l'insertion, un vendeur ne peut pas créer une boutique déjà
  -- approuvée (trg_proteger_admin_shops la remet en attente) : la période
  -- gratuite ne démarre donc ici que pour un admin.
  if new.statut_validation = 'approuvee'
     and new.abonnement_fin is null
     and ((tg_op = 'INSERT' and v_admin)
          or (tg_op = 'UPDATE' and old.statut_validation is distinct from 'approuvee')) then
    select mois_gratuits into v_mois from public.parametres_abonnement where id = 1;
    new.abonnement_fin := now() + make_interval(months => coalesce(v_mois, 2));
  end if;
  return new;
end;
$$;

drop trigger if exists trg_gerer_abonnement_boutique on public.shops;
create trigger trg_gerer_abonnement_boutique
before insert or update on public.shops
for each row execute function public.gerer_abonnement_boutique();

-- ─── 6. Le vendeur déclare un paiement ──────────────────────────
-- Le montant est calculé ici (prix et taux du moment), pas dans l'app.
create or replace function public.declarer_paiement_abonnement(
  p_mois       int,
  p_mode       text,
  p_reference  text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_shop  uuid;
  v_param public.parametres_abonnement%rowtype;
  v_id    uuid;
begin
  if auth.uid() is null then
    raise exception 'non_connecte';
  end if;
  if p_mois is null or p_mois < 1 or p_mois > 12 then
    raise exception 'mois_invalide';
  end if;
  if p_mode not in ('moncash', 'natcash', 'banque', 'especes') then
    raise exception 'mode_invalide';
  end if;
  if p_reference is null or length(trim(p_reference)) < 4 then
    raise exception 'reference_invalide';
  end if;

  select id into v_shop from public.shops
   where proprietaire_id = auth.uid()
   order by created_at limit 1;
  if v_shop is null then
    raise exception 'boutique_introuvable';
  end if;
  if exists (select 1 from public.paiements_abonnement
              where shop_id = v_shop and statut = 'en_attente') then
    raise exception 'paiement_deja_en_attente';
  end if;

  select * into v_param from public.parametres_abonnement where id = 1;

  insert into public.paiements_abonnement
    (shop_id, vendeur_id, mois, montant_usd, taux_htg, montant_htg, mode, reference)
  values
    (v_shop, auth.uid(), p_mois,
     v_param.prix_usd * p_mois,
     v_param.taux_htg,
     round(v_param.prix_usd * p_mois * v_param.taux_htg),
     p_mode, trim(p_reference))
  returning id into v_id;
  return v_id;
end;
$$;

revoke execute on function public.declarer_paiement_abonnement(int, text, text) from public, anon;
grant execute on function public.declarer_paiement_abonnement(int, text, text) to authenticated;

-- ─── 7. L'admin confirme ou refuse un paiement ──────────────────
-- Confirmé : l'abonnement est prolongé de `mois` mois à partir de la
-- date de fin actuelle (ou d'aujourd'hui si elle est déjà passée).
create or replace function public.traiter_paiement_abonnement(
  p_paiement_id  uuid,
  p_confirme     boolean,
  p_note         text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_p     public.paiements_abonnement%rowtype;
  v_fin   timestamptz;
  v_debut timestamptz;
begin
  if not public.is_admin() then
    raise exception 'reserve_admin';
  end if;

  select * into v_p from public.paiements_abonnement where id = p_paiement_id for update;
  if not found then
    raise exception 'paiement_introuvable';
  end if;
  if v_p.statut <> 'en_attente' then
    raise exception 'paiement_deja_traite';
  end if;

  if p_confirme then
    select abonnement_fin into v_fin from public.shops where id = v_p.shop_id for update;
    v_debut := greatest(coalesce(v_fin, now()), now());
    update public.shops
       set abonnement_fin = v_debut + make_interval(months => v_p.mois)
     where id = v_p.shop_id;
    update public.paiements_abonnement
       set statut = 'confirme', note_admin = nullif(trim(p_note), ''),
           periode_debut = v_debut,
           periode_fin = v_debut + make_interval(months => v_p.mois),
           traite_par = auth.uid(), traite_le = now()
     where id = p_paiement_id;
  else
    update public.paiements_abonnement
       set statut = 'refuse', note_admin = nullif(trim(p_note), ''),
           traite_par = auth.uid(), traite_le = now()
     where id = p_paiement_id;
  end if;

  insert into public.admin_logs (admin_id, action, target_id, details)
  values (auth.uid(),
          case when p_confirme then 'confirmer_abonnement' else 'refuser_abonnement' end,
          v_p.shop_id,
          jsonb_build_object('paiement_id', v_p.id, 'mois', v_p.mois,
                             'montant_usd', v_p.montant_usd, 'mode', v_p.mode,
                             'reference', v_p.reference, 'note', p_note));
end;
$$;

revoke execute on function public.traiter_paiement_abonnement(uuid, boolean, text) from public, anon;
grant execute on function public.traiter_paiement_abonnement(uuid, boolean, text) to authenticated;

-- ─── 8. Résumé pour l'écran « Abonnement » du vendeur ───────────
create or replace function public.mon_abonnement()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_shop  public.shops%rowtype;
  v_param public.parametres_abonnement%rowtype;
  v_etat  text;
begin
  select * into v_shop from public.shops
   where proprietaire_id = auth.uid()
   order by created_at limit 1;
  if not found then
    return null;
  end if;
  select * into v_param from public.parametres_abonnement where id = 1;

  v_etat := case
    when v_shop.abonnement_fin is null then 'pas_commence'
    when v_shop.abonnement_fin > now() then 'actif'
    when v_shop.abonnement_fin + make_interval(days => v_param.jours_grace) > now() then 'grace'
    else 'expire'
  end;

  return jsonb_build_object(
    'shop_id',          v_shop.id,
    'abonnement_fin',   v_shop.abonnement_fin,
    'fin_grace',        v_shop.abonnement_fin + make_interval(days => v_param.jours_grace),
    'etat',             v_etat,
    'masquage_auto',    v_param.masquage_auto,
    'prix_usd',         v_param.prix_usd,
    'taux_htg',         v_param.taux_htg,
    'prix_htg',         round(v_param.prix_usd * v_param.taux_htg),
    'mois_gratuits',    v_param.mois_gratuits,
    'jours_grace',      v_param.jours_grace,
    'moncash_numero',   v_param.moncash_numero,
    'natcash_numero',   v_param.natcash_numero,
    'banque_infos',     v_param.banque_infos
  );
end;
$$;

revoke execute on function public.mon_abonnement() from public, anon;
grant execute on function public.mon_abonnement() to authenticated;
