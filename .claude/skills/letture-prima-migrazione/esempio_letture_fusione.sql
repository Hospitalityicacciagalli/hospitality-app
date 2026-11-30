-- ============================================================
-- LETTURE PRIMA DELLA MIGRAZIONE «FUSIONE ED ELIMINAZIONE»
-- 24 novembre 2026 — SOLA LETTURA, nessuna scrive niente.
--
-- Come si eseguono (SQL Editor di Supabase):
--   * UNA lettura alla volta, in una query nuova, nell'ordine F1 → F8.
--   * Copiare da «select» (o «with») fino al punto e virgola.
--   * Risultato → «Download CSV» → salvare in «Claude outputs» col
--     nome indicato (es. Fusione_F1.csv).
--   * Prima di mandarmelo, guardare l'intestazione del CSV: deve avere
--     le colonne scritte qui sotto (lezione L1 del 18/11).
--
-- Costo (regola 40): F1–F6 leggono solo il catalogo del database
-- (qualche centinaio di righe di sistema): meno di un secondo, nessun
-- effetto sull'app. F7 conta righe di tabelle piccole (le piu' grandi:
-- customers ~840, reservations ~770). F8 scorre le ~840 schede una
-- volta e per le poche trovate usa gli indici per cliente (letti il
-- 23/11, S4). Nessun join fra insiemi grandi.
-- ============================================================


-- ------------------------------------------------------------
-- F1 — CHI PUNTA A customers, letto dal catalogo ADESSO (regola 58),
--      piu' le colonne «cliente/customer» che NON hanno chiave esterna
--      (il database non le protegge, ma la fusione deve saperlo).
-- Salvare come: Fusione_F1.csv
-- Colonne: tipo, tabella, colonna, tipo_colonna, se_si_cancella, vincolo
--
-- PREVISIONE (dichiarata prima):
--   chiave esterna: 10 righe, le stesse del 18/11 —
--     reservations.customer_id blocca; prenotazione_clienti.cliente_id
--     blocca; eventi.cliente_id blocca; customers.merged_into blocca;
--     customers_fusioni.sopravvissuto_id blocca; customer_allergens,
--     gdpr_consents, hic_clienti_legame, customers_non_fusioni a_id e
--     b_id «cancella anche loro». Nessuna nuova dalla 64–67.
--   senza chiave esterna: da 5 a 9 righe —
--     daily_reservations.customer_id (uuid, la tabella morta),
--     hic_prenotazioni.customer_id (bigint di HiC, non nostro),
--     hic_prenotazioni.cliente_esistente, hic_clienti_legame.hic_customer_id,
--     customers.allergie_cliente (testo: il filtro sul nome la prende,
--     e' rumore), e 1–3 colonne del verbale (customers_fusioni_schede /
--     _legami), che di proposito non puntano.
--   ⚠️ Se compare una tabella nuova, o una colonna uuid «cliente» senza
--      chiave esterna fuori da daily_reservations e dal verbale: FERMARSI.
-- ------------------------------------------------------------
select 'chiave esterna' as tipo,
       c.conrelid::regclass::text as tabella,
       a.attname as colonna,
       format_type(a.atttypid, a.atttypmod) as tipo_colonna,
       case c.confdeltype
         when 'a' then 'blocca'
         when 'r' then 'blocca'
         when 'c' then 'cancella anche loro'
         when 'n' then 'svuota il campo'
         when 'd' then 'mette il valore di base'
       end as se_si_cancella,
       c.conname as vincolo
from pg_constraint c
join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
where c.contype = 'f'
  and c.confrelid = 'public.customers'::regclass
union all
select 'colonna senza chiave esterna',
       t.oid::regclass::text,
       a.attname,
       format_type(a.atttypid, a.atttypmod),
       '—',
       '—'
from pg_attribute a
join pg_class t on t.oid = a.attrelid
join pg_namespace n on n.oid = t.relnamespace
where n.nspname = 'public'
  and t.relkind in ('r', 'p')
  and a.attnum > 0
  and not a.attisdropped
  and (a.attname ilike '%customer%' or a.attname ilike '%cliente%')
  and not exists (
    select 1 from pg_constraint c
    where c.contype = 'f' and c.conrelid = t.oid and a.attnum = any (c.conkey)
  )
order by 1, 2, 3;


-- ------------------------------------------------------------
-- F2 — LE COLONNE della lapide e delle tabelle che la fusione toccherà
--      (regola 29: i tipi si leggono, non si indovinano).
-- Salvare come: Fusione_F2.csv
-- Colonne: tabella, n, colonna, tipo, obbligatoria, valore_di_base
--
-- PREVISIONE:
--   customers: 18–24 colonne; first_name e last_name obbligatorie;
--     merged_into uuid, merged_il timestamptz, merged_da uuid,
--     merged_da_nome text, tutte facoltative.
--   customers_fusioni: 5–8 colonne (id, sopravvissuto_id, quando, chi,
--     forse una nota e un «annullata il»).
--   customers_fusioni_schede: 3–5 (fusione, scheda, fotografia jsonb).
--   customers_fusioni_legami: 4–7 (fusione, tabella, riga, da quale
--     scheda).
--   customers_non_fusioni: a_id, b_id + chi/quando (3–5).
--   prenotazione_clienti: prenotazione_id, cliente_id, camera, ordine.
--   customer_allergens, gdpr_consents, hic_clienti_legame: 3–8 ciascuna.
--   ⚠️ Non so se customers_fusioni ha già un campo per «annullata»:
--      è la cosa che questa lettura deve dire.
-- ------------------------------------------------------------
select t.oid::regclass::text as tabella,
       a.attnum as n,
       a.attname as colonna,
       format_type(a.atttypid, a.atttypmod) as tipo,
       case when a.attnotnull then 'sì' else 'no' end as obbligatoria,
       pg_get_expr(d.adbin, d.adrelid) as valore_di_base
from pg_class t
join pg_attribute a on a.attrelid = t.oid and a.attnum > 0 and not a.attisdropped
left join pg_attrdef d on d.adrelid = t.oid and d.adnum = a.attnum
where t.oid in (
  select to_regclass('public.' || x) from unnest(array[
    'customers', 'customers_fusioni', 'customers_fusioni_schede',
    'customers_fusioni_legami', 'customers_non_fusioni',
    'prenotazione_clienti', 'customer_allergens', 'gdpr_consents',
    'hic_clienti_legame'
  ]) as x
)
order by 1, 2;


-- ------------------------------------------------------------
-- F3 — I VINCOLI di quelle stesse tabelle (chiavi, unicità, controlli)
--      e gli indici unici: dicono dove un ripuntamento può scontrarsi
--      (es. la stessa persona due volte nella stessa prenotazione).
-- Salvare come: Fusione_F3.csv
-- Colonne: tabella, tipo, nome, definizione
--
-- PREVISIONE:
--   prenotazione_clienti: un'unicità su (prenotazione_id, cliente_id)
--     → nel caso DE CRESCENZO il ripuntamento SCONTREREBBE: la fusione
--     dovrà togliere la riga doppia, non spostarla.
--   customer_allergens: unicità su (customer_id, allergen…) → stesso
--     problema se le due schede hanno lo stesso allergene.
--   gdpr_consents: forse nessuna unicità.
--   hic_clienti_legame: chiave su hic_customer_id → nessuno scontro.
--   customers_non_fusioni: chiave (a_id, b_id) + controllo a_id < b_id.
--   customers: chiave + 0–2 controlli (source, category).
-- ------------------------------------------------------------
select c.conrelid::regclass::text as tabella,
       case c.contype when 'p' then 'chiave' when 'u' then 'unico'
                      when 'c' then 'controllo' when 'f' then 'chiave esterna'
                      else c.contype::text end as tipo,
       c.conname as nome,
       pg_get_constraintdef(c.oid) as definizione
from pg_constraint c
where c.conrelid in (
  select to_regclass('public.' || x) from unnest(array[
    'customers', 'customers_fusioni', 'customers_fusioni_schede',
    'customers_fusioni_legami', 'customers_non_fusioni',
    'prenotazione_clienti', 'customer_allergens', 'gdpr_consents',
    'hic_clienti_legame'
  ]) as x
)
union all
select i.indrelid::regclass::text,
       'indice unico',
       ic.relname,
       pg_get_indexdef(i.indexrelid)
from pg_index i
join pg_class ic on ic.oid = i.indexrelid
where i.indisunique
  and not exists (select 1 from pg_constraint c where c.conindid = i.indexrelid)
  and i.indrelid in (
  select to_regclass('public.' || x) from unnest(array[
    'customers', 'customers_fusioni', 'customers_fusioni_schede',
    'customers_fusioni_legami', 'customers_non_fusioni',
    'prenotazione_clienti', 'customer_allergens', 'gdpr_consents',
    'hic_clienti_legame'
  ]) as x
)
order by 1, 2, 3;


-- ------------------------------------------------------------
-- F4 — I CORPI delle funzioni da RIUSARE, non riscrivere (regola 31):
--      il gettone (firmatario, eventi_firma_modifica), il permesso
--      (permesso_utente), le due eliminazioni della 63 (il modello da
--      copiare per «chi punta contro»), i candidati (hic_candidati_cliente,
--      migrazione 50: NON è nel repository).
-- Salvare come: Fusione_F4.csv
-- Colonne: funzione, argomenti, definer, corpo
--
-- PREVISIONE: 6 righe. firmatario, eventi_firma_modifica, tipologia_elimina,
--   spazio_elimina e permesso_utente «definer = sì»; hic_candidati_cliente
--   forse «no». firmatario e spazio_elimina uguali al file della 60/63 nel
--   repository. permesso_utente legge prima profile.permissions e poi
--   permessi_ruolo (regola 31: è la copia SQL di DEFAULT_PERMS_BY_ROLE).
--   hic_candidati_cliente: filtra is_active = true e NON guarda
--   merged_into (nessun file lo guarda).
-- ------------------------------------------------------------
select p.proname as funzione,
       pg_get_function_identity_arguments(p.oid) as argomenti,
       case when p.prosecdef then 'sì' else 'no' end as definer,
       pg_get_functiondef(p.oid) as corpo
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('firmatario', 'eventi_firma_modifica', 'permesso_utente',
                    'tipologia_elimina', 'spazio_elimina', 'hic_candidati_cliente')
order by 1;


-- ------------------------------------------------------------
-- F5 — LE REGOLE DI ACCESSO (pg_policies) su customers e sulle tabelle
--      che la fusione tocca.
-- Salvare come: Fusione_F5.csv
-- Colonne: tabella, regola, comando, ruoli, condizione_lettura, condizione_scrittura
--
-- PREVISIONE:
--   customers: chiunque col login legge e scrive (insert/update), forse
--     una «delete» aperta (oggi «Azzera importati» riesce a cancellare).
--   customers_fusioni / _schede / _legami / _non_fusioni: RLS accesa,
--     0–1 regole ciascuna (sola lettura per authenticated, o nessuna).
--   prenotazione_clienti, customer_allergens, gdpr_consents: scrittura
--     aperta a authenticated.
--   hic_clienti_legame: lettura a tutti, scrittura a authenticated.
-- ------------------------------------------------------------
select tablename as tabella,
       policyname as regola,
       cmd as comando,
       array_to_string(roles, ', ') as ruoli,
       qual as condizione_lettura,
       with_check as condizione_scrittura
from pg_policies
where schemaname = 'public'
  and tablename in ('customers', 'customers_fusioni', 'customers_fusioni_schede',
                    'customers_fusioni_legami', 'customers_non_fusioni',
                    'prenotazione_clienti', 'customer_allergens', 'gdpr_consents',
                    'hic_clienti_legame')
order by 1, 2;


-- ------------------------------------------------------------
-- F6 — I TRIGGER su customers (e sulle tabelle di fusione) e i DIRITTI
--      di tabella di anon/authenticated (la regola 66 ha insegnato che
--      le regole di accesso non bastano: contano anche i diritti).
-- Salvare come: Fusione_F6.csv
-- Colonne: tabella, cosa, nome, dettaglio
--
-- PREVISIONE:
--   trigger: 0–2 su customers (al più un updated_at); nessuno sulle
--     tabelle di fusione.
--   diritti: «RLS accesa» = sì su tutte; anon senza scrittura su tutte;
--     authenticated con select/insert/update/delete su customers e sulle
--     tabelle collegate; sulle tabelle di fusione forse tutti i diritti
--     di base (la 48 non li ha tolti) → la fusione andrà fatta passare
--     SOLO da una funzione, e quei diritti tolti.
-- ------------------------------------------------------------
select tg.tgrelid::regclass::text as tabella,
       'trigger' as cosa,
       tg.tgname as nome,
       pg_get_triggerdef(tg.oid) as dettaglio
from pg_trigger tg
where not tg.tgisinternal
  and tg.tgrelid in (
  select to_regclass('public.' || x) from unnest(array[
    'customers', 'customers_fusioni', 'customers_fusioni_schede',
    'customers_fusioni_legami', 'customers_non_fusioni'
  ]) as x
)
union all
select t.oid::regclass::text,
       'diritti',
       r.ruolo,
       'RLS accesa: ' || case when t.relrowsecurity then 'sì' else 'no' end
       || ' · select ' || case when has_table_privilege(r.ruolo, t.oid, 'select') then 'sì' else 'no' end
       || ' · insert ' || case when has_table_privilege(r.ruolo, t.oid, 'insert') then 'sì' else 'no' end
       || ' · update ' || case when has_table_privilege(r.ruolo, t.oid, 'update') then 'sì' else 'no' end
       || ' · delete ' || case when has_table_privilege(r.ruolo, t.oid, 'delete') then 'sì' else 'no' end
from pg_class t
cross join (values ('anon'), ('authenticated')) as r(ruolo)
where t.oid in (
  select to_regclass('public.' || x) from unnest(array[
    'customers', 'customers_fusioni', 'customers_fusioni_schede',
    'customers_fusioni_legami', 'customers_non_fusioni',
    'prenotazione_clienti', 'customer_allergens', 'gdpr_consents',
    'hic_clienti_legame'
  ]) as x
)
order by 1, 2, 3;


-- ------------------------------------------------------------
-- F7 — QUANTE RIGHE ci sono già nella lapide e nel verbale.
-- Salvare come: Fusione_F7.csv
-- Colonne: cosa, righe
--
-- PREVISIONE: lapide 0, verbale 0 / 0 / 0, «no» 0 (nessuna pagina li
--   scrive). Schede in tutto: 840–850 (840 il 23/11), disattivate 4–12.
--   ⚠️ Un numero diverso da zero nelle prime cinque righe vuol dire che
--   qualcuno ha scritto a mano nel verbale: FERMARSI.
-- ------------------------------------------------------------
select 'lapide: schede con merged_into' as cosa,
       (select count(*) from public.customers where merged_into is not null) as righe
union all select 'verbale: customers_fusioni', (select count(*) from public.customers_fusioni)
union all select 'verbale: customers_fusioni_schede', (select count(*) from public.customers_fusioni_schede)
union all select 'verbale: customers_fusioni_legami', (select count(*) from public.customers_fusioni_legami)
union all select 'memoria dei «no»: customers_non_fusioni', (select count(*) from public.customers_non_fusioni)
union all select 'schede in tutto', (select count(*) from public.customers)
union all select 'schede disattivate', (select count(*) from public.customers where is_active is not true)
union all select 'legami HiC', (select count(*) from public.hic_clienti_legame);


-- ------------------------------------------------------------
-- F8 — IL CASO DI PROVA: DE CRESCENZO STEFANO (0.4 v77, punto 4).
--      Ogni scheda che contiene «crescenzo», e sotto ogni cosa che la usa.
-- Salvare come: Fusione_F8.csv
-- Colonne: cognome, nome, scheda, origine, attiva, creata, telefono,
--          email, uso, data, dettaglio
--
-- PREVISIONE: 2 schede «De Crescenzo Stefano» (forse una in maiuscolo),
--   nate a mano; sulla prenotazione del 27/11 una è intestatario
--   (reservations + riga ordine 0) e l'altra collegata (riga ordine ≥ 1).
--   Forse altre 0–3 schede «Crescenzo» non pertinenti. Nessun evento,
--   nessun legame HiC, 0–1 consensi.
-- ------------------------------------------------------------
with s as (
  select c.id, c.first_name, c.last_name, c.source, c.is_active,
         c.created_at, c.phone, c.email
  from public.customers c
  where lower(coalesce(c.last_name, '') || ' ' || coalesce(c.first_name, '')) like '%crescenzo%'
)
select s.last_name as cognome, s.first_name as nome, s.id as scheda,
       s.source as origine, s.is_active as attiva,
       to_char(s.created_at, 'DD/MM/YYYY HH24:MI') as creata,
       s.phone as telefono, s.email,
       '0 scheda' as uso, null::text as data, null::text as dettaglio
from s
union all
select s.last_name, s.first_name, s.id, null, null, null, null, null,
       '1 prenotazione: intestatario (reservations)',
       to_char(r.reservation_date, 'DD/MM/YYYY'),
       r.meal_type || ' · ' || coalesce(r.status, '') || ' · ' || r.id::text
from s join public.reservations r on r.customer_id = s.id
union all
select s.last_name, s.first_name, s.id, null, null, null, null, null,
       '2 prenotazione: prenotazione_clienti ordine ' || coalesce(pc.ordine::text, '?'),
       to_char(r.reservation_date, 'DD/MM/YYYY'),
       r.meal_type || ' · ' || coalesce(r.status, '') || ' · ' || r.id::text
from s
join public.prenotazione_clienti pc on pc.cliente_id = s.id
join public.reservations r on r.id = pc.prenotazione_id
union all
select s.last_name, s.first_name, s.id, null, null, null, null, null,
       '3 evento', null, e.titolo || ' · ' || coalesce(e.stato, '')
from s join public.eventi e on e.cliente_id = s.id
union all
select s.last_name, s.first_name, s.id, null, null, null, null, null,
       '4 allergeni', null, count(*)::text
from s join public.customer_allergens x on x.customer_id = s.id
group by s.last_name, s.first_name, s.id
union all
select s.last_name, s.first_name, s.id, null, null, null, null, null,
       '5 consensi privacy', null, count(*)::text
from s join public.gdpr_consents x on x.customer_id = s.id
group by s.last_name, s.first_name, s.id
union all
select s.last_name, s.first_name, s.id, null, null, null, null, null,
       '6 legame HiC', null, x.hic_customer_id::text
from s join public.hic_clienti_legame x on x.customer_id = s.id
order by 1, 2, 3, 9, 10;
