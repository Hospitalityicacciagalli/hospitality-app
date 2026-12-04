-- ============================================================
-- MIGRAZIONE 72 — CHI NON HA FATTO IL LOGIN VEDE SOLO IL LISTINO DI /ordina
-- 4 dicembre 2026
--
-- COSA SI È SCOPERTO (letture A1–A7 del 30/11, Confronto_Anon_2026-11-30.md):
--   dopo la 69 e la 70 chi non ha fatto il login (ruolo «anon», la chiave
--   pubblica scritta nel programma) non legge nessun dato. Ma lo ferma UNA
--   sola cosa, le regole di accesso (RLS):
--   * anon ha ancora tutti i diritti di base su 84 tabelle su 91;
--   * anon può eseguire 42 funzioni (le pagine le chiamano solo col login),
--     fra cui set_pin, reset_pin, admin_list_user_emails che girano coi
--     pieni poteri e si difendono solo col loro controllo interno;
--   * ogni tabella, sequenza o funzione NUOVA nasce aperta ad anon
--     (privilegi di base di Supabase).
--   Senza login il programma usa solo la pagina /ordina (ordine dal
--   lettino): legge listino_bordo, camere, categorie_bordo ed esegue
--   crea_ordine_bordo. Login e «reimposta password» non usano tabelle.
--   sync_hic.py e gli altri strumenti usano la chiave segreta
--   (service_role), controllato il 04/12: questa migrazione non li tocca.
--
-- DECISIONE (Florestano, 04/12, «vai avanti su tutto»): i tre interventi
--   della proposta.
--   1. funzioni: anon esegue solo crea_ordine_bordo (passi 1–3);
--   2. tabelle e sequenze: anon legge solo le tre tabelle di /ordina
--      (passi 4–6);
--   3. privilegi di base: le cose nuove create da postgres nascono chiuse
--      ad anon, e le funzioni nuove chiuse a PUBLIC (passi 7–10).
--
-- ⚠️ Un diritto dato a PUBLIC vale anche per anon. Per questo, come nella
--    70, PRIMA si dà l'esecuzione per nome a authenticated e service_role
--    (passo 1), POI la si toglie a public e anon (passo 2).
-- ⚠️ Fra il passo 4 e il passo 5 la pagina /ordina non vede il listino
--    (meno di un minuto). Eseguirli uno dopo l'altro.
--
-- PASSI:
--   0   sola lettura, PUNTO D'ARRESTO
--   1   41 funzioni: esecuzione data per nome a authenticated e service_role
--   2   41 funzioni: esecuzione tolta a public e anon
--   3   crea_ordine_bordo: esecuzione data per nome ad anon (resta aperta)
--   4   tutte le tabelle e viste di public: via ogni diritto a public e anon
--   5   le tre tabelle di /ordina: lettura ridata ad anon
--   6   tutte le sequenze di public: via ogni diritto ad anon
--   7   privilegi di base, tabelle nuove: niente ad anon
--   8   privilegi di base, sequenze nuove: niente ad anon
--   9   privilegi di base, funzioni nuove in public: niente ad anon
--   10  privilegi di base, funzioni nuove: niente a PUBLIC
--   11  notify pgrst
--   V1  verifica (stessa lettura del passo 0)
--   V2  verifica: cosa resta ad anon, uno per uno
--
-- COSA NON FA: non cancella niente; non tocca la RLS né le regole di
-- accesso; non cambia NIENTE per chi ha fatto il login (authenticated) né
-- per la chiave segreta (service_role); non tocca le 8 funzioni dei
-- trigger (non si chiamano da fuori); non mette limiti a crea_ordine_bordo
-- (decisione a parte, 0.8 v79). I privilegi di base degli oggetti creati
-- da supabase_admin sono di Supabase e restano come sono.
-- Tutti i passi sono ripetibili. Si esegue UN PASSO ALLA VOLTA, in ordine.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: cosa può fare anon oggi, in una riga.
-- Salvare come: Migrazione_72_p0.csv
--
-- PREVISIONE (dalle letture del 30/11; la 71 non ha aperto niente):
--   tabelle_anon                 = 84
--   tabelle_public               = 0
--   tabelle_authenticated_legge  = un numero: SCRIVERLO sul foglio, serve in V1
--   funzioni_anon                = 42
--   funzioni_authenticated       = un numero: SCRIVERLO sul foglio, serve in V1
--   sequenze_anon                = un numero qualunque (anche 0)
--   base_anon                    = 3
--   base_funzioni_chiuse         = 0
--   ordina_funzione              = sì
--   ordina_tabelle               = 3
--
-- ⛔ PUNTO D'ARRESTO: FERMARSI e scrivere a Claude se
--    * tabelle_public non è 0 (qualche tabella ha diritti dati a PUBLIC:
--      il passo 4 li toglierebbe anche a chi ha il login);
--    * funzioni_anon non è 42 (né 1, se si sta ripetendo la migrazione);
--    * tabelle_anon non è 84 (né 3, se si sta ripetendo la migrazione).
-- ------------------------------------------------------------
with
rel as (
  select c.oid, c.relname, c.relacl
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relkind in ('r', 'p', 'f', 'v', 'm')
),
fun as (
  select p.oid
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.prokind in ('f', 'p')
    and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
    and not exists (select 1 from pg_depend e
                    where e.classid = 'pg_proc'::regclass
                      and e.objid = p.oid
                      and e.deptype = 'e')
),
seq as (
  select c.oid,
         case when c.relkind = 'S'
              then has_sequence_privilege('anon', c.oid, 'USAGE, SELECT, UPDATE')
              else false end as anon_usa
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relkind = 'S'
)
select
  (select count(*) from rel
    where has_table_privilege('anon', rel.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')) as tabelle_anon,
  (select count(*) from rel
    where exists (select 1 from aclexplode(coalesce(rel.relacl, '{}'::aclitem[])) a where a.grantee = 0)) as tabelle_public,
  (select count(*) from rel
    where has_table_privilege('authenticated', rel.oid, 'SELECT')) as tabelle_authenticated_legge,
  (select count(*) from fun
    where has_function_privilege('anon', fun.oid, 'EXECUTE')) as funzioni_anon,
  (select count(*) from fun
    where has_function_privilege('authenticated', fun.oid, 'EXECUTE')) as funzioni_authenticated,
  (select count(*) from seq
    where seq.anon_usa) as sequenze_anon,
  (select count(*) from pg_default_acl d
    where d.defaclrole = 'postgres'::regrole
      and d.defaclnamespace = 'public'::regnamespace
      and array_to_string(d.defaclacl, ' ') ~ '(^| )anon=') as base_anon,
  (select count(*) from pg_default_acl d
    where d.defaclrole = 'postgres'::regrole
      and d.defaclnamespace = 0
      and d.defaclobjtype = 'f') as base_funzioni_chiuse,
  case when has_function_privilege('anon', 'public.crea_ordine_bordo(text,text,text,text,jsonb)'::regprocedure, 'EXECUTE')
       then 'sì' else 'no' end as ordina_funzione,
  (select count(*) from rel
    where rel.relname in ('listino_bordo', 'camere', 'categorie_bordo')
      and has_table_privilege('anon', rel.oid, 'SELECT')) as ordina_tabelle;


-- ------------------------------------------------------------
-- PASSO 1 — le 41 funzioni: esecuzione data PER NOME a chi ha il login
--           e alla chiave segreta (sync_hic.py usa hic_clienti_perimetro).
--           Prima del passo 2.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function
  public.admin_list_user_emails(),
  public.is_super_admin(),
  public.puo_gestire_utenti(),
  public.reset_pin(uuid),
  public.set_pin(text),
  public.check_availability(date, text, integer),
  public.hic_anticipo_distribuzione(date, date),
  public.hic_anticipo_totale(date, date),
  public.hic_anticipo(date, date),
  public.hic_camere_notte_totale(date),
  public.hic_camere_notte(date),
  public.hic_candidati_cliente(text, text, text, text, bigint, uuid),
  public.hic_capacita(),
  public.hic_clienti_perimetro(integer),
  public.hic_consumi_da_classificare_conteggio(date, date, text, text),
  public.hic_consumi_da_classificare(date, date, text, text, integer),
  public.hic_consumi_macro(date, date, text, text),
  public.hic_consumi(date, date, text, text),
  public.hic_elenco_righe_conteggio(date, date, text, text, text, integer),
  public.hic_elenco_righe(date, date, text, text, text, integer, text, integer, integer),
  public.hic_email_alias(text),
  public.hic_eventi_ok(boolean, text),
  public.hic_medie(date, date, text, text),
  public.hic_normalizza_telefono(text),
  public.hic_normalizza(text),
  public.hic_occupazione_totale(date, date),
  public.hic_ospiti_giorno(date),
  public.hic_ospiti_lingua(date, date),
  public.hic_ospiti_totale(date, date),
  public.hic_ospiti(date, date),
  public.hic_per_canale(date, date, text, text),
  public.hic_per_categoria(date, date, text, text),
  public.hic_per_mese(date, date, text, text),
  public.hic_perimetro_ok(text, boolean, boolean, text),
  public.hic_prefisso(text),
  public.hic_tasso_preventivi(date, date),
  public.hic_totali(date, date, text, text),
  public.hic_ultimo_aggiornamento(),
  public.limite_effettivo(date, text),
  public.prenotazioni_da_normalizzare(date, date, boolean, integer),
  public.stip_ferie_situazione(uuid, integer)
to authenticated, service_role;


-- ------------------------------------------------------------
-- PASSO 2 — le stesse 41 funzioni: esecuzione tolta a public e anon.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function
  public.admin_list_user_emails(),
  public.is_super_admin(),
  public.puo_gestire_utenti(),
  public.reset_pin(uuid),
  public.set_pin(text),
  public.check_availability(date, text, integer),
  public.hic_anticipo_distribuzione(date, date),
  public.hic_anticipo_totale(date, date),
  public.hic_anticipo(date, date),
  public.hic_camere_notte_totale(date),
  public.hic_camere_notte(date),
  public.hic_candidati_cliente(text, text, text, text, bigint, uuid),
  public.hic_capacita(),
  public.hic_clienti_perimetro(integer),
  public.hic_consumi_da_classificare_conteggio(date, date, text, text),
  public.hic_consumi_da_classificare(date, date, text, text, integer),
  public.hic_consumi_macro(date, date, text, text),
  public.hic_consumi(date, date, text, text),
  public.hic_elenco_righe_conteggio(date, date, text, text, text, integer),
  public.hic_elenco_righe(date, date, text, text, text, integer, text, integer, integer),
  public.hic_email_alias(text),
  public.hic_eventi_ok(boolean, text),
  public.hic_medie(date, date, text, text),
  public.hic_normalizza_telefono(text),
  public.hic_normalizza(text),
  public.hic_occupazione_totale(date, date),
  public.hic_ospiti_giorno(date),
  public.hic_ospiti_lingua(date, date),
  public.hic_ospiti_totale(date, date),
  public.hic_ospiti(date, date),
  public.hic_per_canale(date, date, text, text),
  public.hic_per_categoria(date, date, text, text),
  public.hic_per_mese(date, date, text, text),
  public.hic_perimetro_ok(text, boolean, boolean, text),
  public.hic_prefisso(text),
  public.hic_tasso_preventivi(date, date),
  public.hic_totali(date, date, text, text),
  public.hic_ultimo_aggiornamento(),
  public.limite_effettivo(date, text),
  public.prenotazioni_da_normalizzare(date, date, boolean, integer),
  public.stip_ferie_situazione(uuid, integer)
from public, anon;


-- ------------------------------------------------------------
-- PASSO 3 — crea_ordine_bordo resta aperta: esecuzione data PER NOME
--           ad anon (oggi gli arriva forse solo da PUBLIC), a chi ha il
--           login e alla chiave segreta.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function public.crea_ordine_bordo(text, text, text, text, jsonb) to anon, authenticated, service_role;


-- ------------------------------------------------------------
-- PASSO 4 — tutte le tabelle e le viste di public: via ogni diritto a
--           public e anon. Chi ha il login non perde niente.
--           ⚠️ Da qui al passo 5 /ordina non vede il listino: eseguire
--           subito il passo 5.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke all on all tables in schema public from public, anon;


-- ------------------------------------------------------------
-- PASSO 5 — le tre tabelle di /ordina: lettura ridata ad anon. Le regole
--           di accesso già esistenti fanno vedere solo le camere attive,
--           i prodotti disponibili e tutte le categorie.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant select on table public.listino_bordo, public.camere, public.categorie_bordo to anon;


-- ------------------------------------------------------------
-- PASSO 6 — tutte le sequenze di public: via ogni diritto ad anon
--           (/ordina non ne usa: l'ordine lo scrive la funzione).
--           Solo anon, non public: il passo 0 non controlla se qualche
--           sequenza serve a chi ha il login attraverso PUBLIC.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke all on all sequences in schema public from anon;


-- ------------------------------------------------------------
-- PASSO 7 — privilegi di base: le tabelle e viste che postgres creerà
--           in public non daranno più niente ad anon.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter default privileges for role postgres in schema public revoke all on tables from anon;


-- ------------------------------------------------------------
-- PASSO 8 — privilegi di base: le sequenze nuove, niente ad anon.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter default privileges for role postgres in schema public revoke all on sequences from anon;


-- ------------------------------------------------------------
-- PASSO 9 — privilegi di base: le funzioni nuove in public, niente ad anon.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter default privileges for role postgres in schema public revoke all on functions from anon;


-- ------------------------------------------------------------
-- PASSO 10 — privilegi di base: le funzioni nuove create da postgres non
--            saranno più eseguibili da PUBLIC (cioè da tutti). In public
--            le riceveranno comunque authenticated e service_role.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter default privileges for role postgres revoke execute on functions from public;


-- ------------------------------------------------------------
-- PASSO 11 — l'interfaccia del database rilegge lo schema.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- V1 — verifica: la stessa lettura del passo 0.
-- Salvare come: Migrazione_72_V1.csv
--
-- PREVISIONE:
--   tabelle_anon                 = 3
--   tabelle_public               = 0
--   tabelle_authenticated_legge  = LO STESSO numero del passo 0
--   funzioni_anon                = 1
--   funzioni_authenticated       = LO STESSO numero del passo 0
--   sequenze_anon                = 0
--   base_anon                    = 0
--   base_funzioni_chiuse         = 1
--   ordina_funzione              = sì
--   ordina_tabelle               = 3
--   ⚠️ Se uno dei due numeri «authenticated» è più basso del passo 0:
--      FERMARSI e scrivere a Claude (qualche pagina col login perde dati).
-- ------------------------------------------------------------
with
rel as (
  select c.oid, c.relname, c.relacl
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relkind in ('r', 'p', 'f', 'v', 'm')
),
fun as (
  select p.oid
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.prokind in ('f', 'p')
    and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
    and not exists (select 1 from pg_depend e
                    where e.classid = 'pg_proc'::regclass
                      and e.objid = p.oid
                      and e.deptype = 'e')
),
seq as (
  select c.oid,
         case when c.relkind = 'S'
              then has_sequence_privilege('anon', c.oid, 'USAGE, SELECT, UPDATE')
              else false end as anon_usa
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relkind = 'S'
)
select
  (select count(*) from rel
    where has_table_privilege('anon', rel.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')) as tabelle_anon,
  (select count(*) from rel
    where exists (select 1 from aclexplode(coalesce(rel.relacl, '{}'::aclitem[])) a where a.grantee = 0)) as tabelle_public,
  (select count(*) from rel
    where has_table_privilege('authenticated', rel.oid, 'SELECT')) as tabelle_authenticated_legge,
  (select count(*) from fun
    where has_function_privilege('anon', fun.oid, 'EXECUTE')) as funzioni_anon,
  (select count(*) from fun
    where has_function_privilege('authenticated', fun.oid, 'EXECUTE')) as funzioni_authenticated,
  (select count(*) from seq
    where seq.anon_usa) as sequenze_anon,
  (select count(*) from pg_default_acl d
    where d.defaclrole = 'postgres'::regrole
      and d.defaclnamespace = 'public'::regnamespace
      and array_to_string(d.defaclacl, ' ') ~ '(^| )anon=') as base_anon,
  (select count(*) from pg_default_acl d
    where d.defaclrole = 'postgres'::regrole
      and d.defaclnamespace = 0
      and d.defaclobjtype = 'f') as base_funzioni_chiuse,
  case when has_function_privilege('anon', 'public.crea_ordine_bordo(text,text,text,text,jsonb)'::regprocedure, 'EXECUTE')
       then 'sì' else 'no' end as ordina_funzione,
  (select count(*) from rel
    where rel.relname in ('listino_bordo', 'camere', 'categorie_bordo')
      and has_table_privilege('anon', rel.oid, 'SELECT')) as ordina_tabelle;


-- ------------------------------------------------------------
-- V2 — verifica: TUTTO quello che resta ad anon in public, uno per uno,
--      più i privilegi di base di postgres.
-- Salvare come: Migrazione_72_V2.csv
--
-- PREVISIONE: 8 righe.
--   1 tabella   camere           legge
--   1 tabella   categorie_bordo  legge
--   1 tabella   listino_bordo    legge
--   2 funzione  crea_ordine_bordo(text,text,text,text,jsonb)
--   3 base      postgres in public → funzioni : senza «anon=»
--   3 base      postgres in public → sequenze : senza «anon=»
--   3 base      postgres in public → tabelle  : senza «anon=»
--   3 base      postgres ovunque → funzioni   : solo «postgres=X/postgres»
-- ------------------------------------------------------------
select '1 tabella' as tipo,
       c.relname as nome,
       concat_ws(' ',
         case when has_table_privilege('anon', c.oid, 'SELECT') then 'legge' end,
         case when has_table_privilege('anon', c.oid, 'INSERT') then 'INSERISCE' end,
         case when has_table_privilege('anon', c.oid, 'UPDATE') then 'MODIFICA' end,
         case when has_table_privilege('anon', c.oid, 'DELETE') then 'CANCELLA' end,
         case when has_table_privilege('anon', c.oid, 'TRUNCATE, REFERENCES, TRIGGER') then 'ALTRO' end) as dettaglio
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind in ('r', 'p', 'f', 'v', 'm')
  and has_table_privilege('anon', c.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')
union all
select '2 funzione',
       p.oid::regprocedure::text,
       case when p.prosecdef then 'definer' else 'di chi chiama' end
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.prokind in ('f', 'p')
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
  and has_function_privilege('anon', p.oid, 'EXECUTE')
union all
select '3 base',
       'postgres ' || coalesce('in ' || n.nspname, 'ovunque') || ' → '
       || case d.defaclobjtype when 'r' then 'tabelle' when 'f' then 'funzioni'
                               when 'S' then 'sequenze' else d.defaclobjtype::text end,
       array_to_string(d.defaclacl, ' ')
from pg_default_acl d
left join pg_namespace n on n.oid = d.defaclnamespace
where d.defaclrole = 'postgres'::regrole
  and (d.defaclnamespace = 0 or n.nspname = 'public')
order by 1, 2;
