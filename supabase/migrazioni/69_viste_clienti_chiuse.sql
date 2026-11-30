-- ============================================================
-- MIGRAZIONE 69 — LE DUE VISTE SUI CLIENTI NON SI LEGGONO PIÙ SENZA LOGIN
-- 30 novembre 2026
--
-- COSA SI È SCOPERTO (letture G1 e G2 del 30/11, file
-- Letture_Sospetti_2026-11-30.sql):
--   * customer_summary (nome, telefono, email, note e ALLERGENI di ogni
--     cliente) e daily_reservations (prenotazioni + clienti) sono viste
--     di proprietà di postgres SENZA «security_invoker»: leggono le
--     tabelle con i diritti del proprietario e saltano le regole di
--     accesso (RLS) di customers e reservations.
--   * Tutte e due hanno il diritto SELECT per «anon», cioè per chi non
--     ha fatto il login: con la sola chiave pubblica dell'app (che sta
--     dentro il programma scaricato da ogni browser) si potevano leggere
--     i dati dei clienti, dati sanitari compresi.
--   * NESSUN file del programma usa le due viste (grep su src/,
--     supabase/ e script, 30/11). daily_reservations era già stata
--     chiusa in scrittura dalla 68; la lettura non era stata guardata.
--
-- DECISIONE: Florestano, 30/11 («decidi tu» → migrazione piccola
-- subito, prima della 3a dei nomi sospetti).
--
-- COSA FA:
--   passo 0  — sola lettura: tutte le viste di public leggibili senza
--              login, e la versione del database. PUNTO D'ARRESTO.
--   passo 1  — customer_summary: via ogni diritto ad anon e authenticated.
--   passo 2  — daily_reservations: via ogni diritto ad anon e authenticated.
--   passo 3  — customer_summary diventa «security_invoker»: anche se un
--              giorno qualcuno ridesse il diritto, leggerebbe con le
--              regole di chi chiama, non con quelle di postgres.
--   passo 4  — lo stesso per daily_reservations.
--   passo 5  — notify pgrst.
--   V1       — verifica.
--
-- COSA NON FA:
--   * Non cancella le viste (si potranno cancellare in una sessione a
--     parte, se nessuno le rivuole).
--   * Non tocca le ALTRE viste che il passo 0 dovesse trovare aperte:
--     si guardano una per una prima di chiuderle (alcune potrebbero
--     servire alle pagine).
--   * Non tocca customers né reservations: lì la protezione (RLS) c'è.
--   * service_role e postgres (sync_hic.py, Edge Function, SQL Editor)
--     continuano a leggere come prima.
--
-- PER RIAPRIRE (se mai servisse a una pagina, con il login):
--   grant select on public.customer_summary to authenticated;
--
-- Si esegue UN PASSO ALLA VOLTA, in ordine. Tutti i passi sono
-- ripetibili: rieseguiti, non cambiano niente.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: TUTTE le viste dello schema public che si
--           leggono senza login, con la versione del database.
-- Salvare come: Migrazione_69_p0.csv
--
-- PREVISIONE:
--   almeno 2 righe: customer_summary e daily_reservations, con
--     invoker = no, anon_legge = sì, authenticated_legge = sì.
--   versione: 150000 o più (Postgres 15: serve ai passi 3 e 4).
--   Possono comparire altre viste (per esempio di Hotel in Cloud):
--     questa migrazione NON le tocca, ma il CSV va mandato a Claude.
--
-- ⛔ PUNTO D'ARRESTO: FERMARSI e scrivere a Claude se
--   * customer_summary o daily_reservations NON compaiono
--     (vuol dire che sono già chiuse: guardare V1 invece di procedere);
--   * la versione è sotto 150000.
-- ------------------------------------------------------------
select c.relname as vista,
       case when coalesce(array_to_string(c.reloptions, ','), '') ilike '%security_invoker=true%'
              or coalesce(array_to_string(c.reloptions, ','), '') ilike '%security_invoker=on%'
            then 'sì' else 'no' end as invoker,
       case when has_table_privilege('anon', c.oid, 'SELECT') then 'sì' else 'no' end as anon_legge,
       case when has_table_privilege('authenticated', c.oid, 'SELECT') then 'sì' else 'no' end as authenticated_legge,
       current_setting('server_version_num') as versione
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind in ('v', 'm')
  and has_table_privilege('anon', c.oid, 'SELECT')
order by 1;


-- ------------------------------------------------------------
-- PASSO 1 — customer_summary: nessun diritto a chi non ha fatto il
--           login (anon) né a chi l'ha fatto (authenticated).
--           Nessuna pagina la usa. Ripetibile.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke all on table public.customer_summary from anon, authenticated;


-- ------------------------------------------------------------
-- PASSO 2 — daily_reservations: lo stesso (la scrittura era già
--           stata tolta dalla 68, ora anche la lettura). Ripetibile.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke all on table public.daily_reservations from anon, authenticated;


-- ------------------------------------------------------------
-- PASSO 3 — customer_summary legge con le regole di chi chiama.
--           Ripetibile.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter view public.customer_summary set (security_invoker = true);


-- ------------------------------------------------------------
-- PASSO 4 — daily_reservations legge con le regole di chi chiama.
--           Ripetibile.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter view public.daily_reservations set (security_invoker = true);


-- ------------------------------------------------------------
-- PASSO 5 — l'interfaccia del database rilegge lo schema.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- V1 — verifica (sola lettura), stessa forma della lettura G2.
-- Salvare come: Migrazione_69_V1.csv
--
-- PREVISIONE:
--   3 righe.
--   customer_summary   : opzioni «security_invoker=true», anon_legge no,
--                        authenticated_legge no, rls «—».
--   daily_reservations : uguale a customer_summary.
--   customers          : invariata — opzioni vuote, anon_legge sì,
--                        authenticated_legge sì, rls sì (la protegge
--                        la RLS, come prima).
-- ------------------------------------------------------------
select c.oid::regclass::text as oggetto,
       pg_get_userbyid(c.relowner) as proprietario,
       coalesce(array_to_string(c.reloptions, ', '), '') as opzioni,
       case when has_table_privilege('anon', c.oid, 'SELECT') then 'sì' else 'no' end as anon_legge,
       case when has_table_privilege('authenticated', c.oid, 'SELECT') then 'sì' else 'no' end as authenticated_legge,
       case when c.relkind = 'r' then (case when c.relrowsecurity then 'sì' else 'no' end) else '—' end as rls_attiva_sulla_tabella
from pg_class c
where c.oid in ('public.customer_summary'::regclass,
                'public.daily_reservations'::regclass,
                'public.customers'::regclass)
order by 1;
