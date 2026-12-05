-- ============================================================
-- MIGRAZIONE 73 — RUOLO RISTRETTO sync_hic PER GLI STRUMENTI HiC
-- 5 dicembre 2026
--
-- IL PROBLEMA (punto 1a della roadmap del 05/12, aperto dalla v44):
--   sync_hic.py, carica_prenotazioni.py e carica_addebiti.py entrano nel
--   database con la chiave segreta (sb_secret_…, ruolo service_role), che
--   scavalca ogni regola: chi copia supabase_credenziali.json puo' leggere
--   e modificare cassa, stipendi, clienti, tutto.
--
-- COSA USANO DAVVERO (letto in sync_hic.py e nei due caricatori, 05/12):
--   hic_prenotazioni, hic_addebiti, hic_pagamenti, hic_clienti: leggere,
--     inserire, aggiornare (upsert e «sparito da HiC»);
--   hic_sync_log: leggere (lucchetto fra PC), inserire, aggiornare;
--   la funzione hic_clienti_perimetro(integer).
--   Nessuno cancella niente.
--   E DI NASCOSTO (letture R3–R5 del 05/12): l'automatismo del netto IVA
--   su hic_addebiti (hic_calcola_iva_addebito, gira coi diritti di chi
--   scrive) legge hic_categorie_addebito; l'id di hic_sync_log viene dal
--   contatore hic_sync_log_id_seq.
--   ⚠️ Una regola di accesso che manca NON da' errore in lettura: nasconde
--   le righe. Sulle aliquote vorrebbe dire netto IVA calcolato male in
--   silenzio. Per questo il passo 11 (prova generale) controlla anche che
--   il netto IVA ricalcolato sia identico a quello salvato.
--
-- DECISIONE (Florestano, 05/12, «Sì, strada A»): un ruolo del database
--   tutto suo, «sync_hic», che puo' fare SOLO il lavoro degli strumenti HiC.
--   Gli strumenti entrano con la chiave pubblica + un gettone firmato con
--   la Legacy JWT secret (crea_gettone_sync.py, durata un anno).
--   Il portiere dell'API (authenticator) deve poter «diventare» sync_hic.
--
-- PASSI:
--   0   sola lettura, PUNTO D'ARRESTO
--   1   crea il ruolo sync_hic (senza login, senza poteri)
--   2   authenticator puo' diventare sync_hic (serve al gettone)
--   3   postgres puo' diventare sync_hic (serve SOLO alla prova del passo 11)
--   4   uso dello schema public
--   5   le cinque tabelle HiC: leggere, inserire, aggiornare (niente cancellare)
--   6   hic_categorie_addebito: solo leggere (per il netto IVA)
--   7   contatore hic_sync_log_id_seq
--   8   funzione hic_clienti_perimetro(integer)
--   9   regole di accesso (RLS) per sync_hic sulle sei tabelle
--   10  notify pgrst
--   11  PROVA GENERALE: si mette nei panni di sync_hic, fa una scrittura di
--       ogni tipo, poi annulla tutto. DEVE finire con l'errore «PROVA_OK».
--   V1  verifica (stessa lettura del passo 0)
--   V2  verifica: tutto quello che sync_hic puo' toccare, uno per uno
--
-- COSA NON FA: non cambia niente per chi ha fatto il login, per anon, per
-- la chiave segreta; non cancella niente; non toglie la chiave segreta
-- (si toglie dal file e dal pannello DOPO la prova completa, col verbale);
-- non da' a sync_hic nessun diritto di cancellare.
--
-- COME SI TORNA INDIETRO (se servisse, una riga, effetto immediato):
--   revoke sync_hic from authenticator;
--   → ogni gettone sync_hic smette di funzionare; gli strumenti tornano a
--     funzionare rimettendo nel file la chiave segreta (togliendo la riga
--     "gettone_sync").
--
-- Tutti i passi sono ripetibili. Si esegue UN PASSO ALLA VOLTA, in ordine.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: lo stato di partenza, in una riga.
-- Salvare come: Migrazione_73_p0.csv
--
-- PREVISIONE (dalle letture R1–R7 e G1 del 05/12):
--   tabelle_trovate       = 6
--   tabelle_con_rls       = 6   (G1: anche hic_categorie_addebito ha la RLS)
--   contatore_log         = 1
--   funzione_perimetro    = sì
--   giri_in_corso         = 0
--   ruolo_esiste          = 0   (1 se si sta ripetendo la migrazione)
--   authenticator_membro  = 0   (1 se si sta ripetendo)
--   regole_sync           = 0   (6 se si sta ripetendo)
--
-- ⛔ PUNTO D'ARRESTO: FERMARSI e scrivere a Claude se
--    * tabelle_trovate non e' 6, contatore_log non e' 1,
--      funzione_perimetro e' «no»;
--    * giri_in_corso non e' 0 (un aggiornamento HiC sta girando: aspettare
--      che finisca e rieseguire il passo 0);
--    * ruolo_esiste e' 1 ma NON si sta ripetendo la migrazione
--      (qualcuno ha gia' creato sync_hic: regola 33).
-- ------------------------------------------------------------
select
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r'
      and c.relname in ('hic_prenotazioni','hic_addebiti','hic_pagamenti',
                        'hic_clienti','hic_sync_log','hic_categorie_addebito')) as tabelle_trovate,
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity
      and c.relname in ('hic_prenotazioni','hic_addebiti','hic_pagamenti',
                        'hic_clienti','hic_sync_log','hic_categorie_addebito')) as tabelle_con_rls,
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'S'
      and c.relname = 'hic_sync_log_id_seq') as contatore_log,
  case when to_regprocedure('public.hic_clienti_perimetro(integer)') is not null
       then 'sì' else 'no' end as funzione_perimetro,
  (select count(*) from public.hic_sync_log
    where esito = 'in_corso' and iniziato_il > now() - interval '2 hours') as giri_in_corso,
  (select count(*) from pg_roles where rolname = 'sync_hic') as ruolo_esiste,
  (select count(*) from pg_auth_members m
     join pg_roles r on r.oid = m.roleid
     join pg_roles a on a.oid = m.member
    where r.rolname = 'sync_hic' and a.rolname = 'authenticator') as authenticator_membro,
  (select count(*) from pg_policies
    where schemaname = 'public' and roles @> array['sync_hic']::name[]) as regole_sync;


-- ------------------------------------------------------------
-- PASSO 1 — crea il ruolo sync_hic: senza login (ci si entra solo
--           col gettone, attraverso il portiere), senza nessun potere.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'sync_hic') then
    create role sync_hic nologin noinherit;
  end if;
end
$$;


-- ------------------------------------------------------------
-- PASSO 2 — il portiere dell'API (authenticator) puo' diventare sync_hic.
-- Deve succedere: «Success. No rows returned» (ripetuto: lo stesso, o un
-- avviso che il permesso c'era gia').
-- ------------------------------------------------------------
grant sync_hic to authenticator;


-- ------------------------------------------------------------
-- PASSO 3 — postgres (chi esegue il SQL Editor) puo' diventare sync_hic.
--           Serve SOLO alla prova generale del passo 11. Non da' a
--           postgres niente che non abbia gia'.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant sync_hic to postgres;


-- ------------------------------------------------------------
-- PASSO 4 — uso dello schema public.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant usage on schema public to sync_hic;


-- ------------------------------------------------------------
-- PASSO 5 — le cinque tabelle HiC: leggere, inserire, aggiornare.
--           NIENTE delete, niente truncate.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant select, insert, update
  on table public.hic_prenotazioni, public.hic_addebiti, public.hic_pagamenti,
           public.hic_clienti, public.hic_sync_log
  to sync_hic;


-- ------------------------------------------------------------
-- PASSO 6 — hic_categorie_addebito: solo leggere (la legge l'automatismo
--           del netto IVA quando il giro scrive un addebito).
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant select on table public.hic_categorie_addebito to sync_hic;


-- ------------------------------------------------------------
-- PASSO 7 — il contatore degli id di hic_sync_log.
--   (R5: e' una colonna «identity», che di solito non chiede questo
--   diritto: lo si da' lo stesso, non apre niente oltre al contatore.)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant usage on sequence public.hic_sync_log_id_seq to sync_hic;


-- ------------------------------------------------------------
-- PASSO 8 — la funzione del perimetro clienti (Livello C).
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function public.hic_clienti_perimetro(integer) to sync_hic;


-- ------------------------------------------------------------
-- PASSO 9 — le regole di accesso (RLS) per sync_hic.
--   Le cinque tabelle HiC: sync_hic vede e scrive tutte le righe (e' uno
--   specchio di HiC, non ci sono righe «di qualcuno»). Cancellare resta
--   impossibile lo stesso: il passo 5 non da' il diritto.
--   hic_categorie_addebito: solo vedere.
--   Le regole che esistono gia' (lettura per chi ha il login) NON si toccano.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
do $$
declare
  r record;
begin
  for r in
    select * from (values
      ('hic_prenotazioni',       'hic_pren_sync',         'all'),
      ('hic_addebiti',           'hic_add_sync',          'all'),
      ('hic_pagamenti',          'hic_pag_sync',          'all'),
      ('hic_clienti',            'hic_clienti_sync',      'all'),
      ('hic_sync_log',           'hic_sync_log_sync',     'all'),
      ('hic_categorie_addebito', 'hic_cat_add_sync_lettura', 'select')
    ) as v(tabella, nome, comando)
  loop
    if not exists (select 1 from pg_policies
                   where schemaname = 'public'
                     and tablename = r.tabella
                     and policyname = r.nome) then
      if r.comando = 'all' then
        execute format('create policy %I on public.%I for all to sync_hic using (true) with check (true)',
                       r.nome, r.tabella);
      else
        execute format('create policy %I on public.%I for select to sync_hic using (true)',
                       r.nome, r.tabella);
      end if;
    end if;
  end loop;
end
$$;


-- ------------------------------------------------------------
-- PASSO 10 — l'API rilegge lo schema.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- PASSO 11 — PROVA GENERALE, senza lasciare traccia.
--   Si mette nei panni di sync_hic e fa, sulle righe vere, tutto quello
--   che fa un giro: chiama il perimetro, legge ogni tabella, apre e chiude
--   una riga del registro dei giri, riscrive su se stessa l'ultima
--   prenotazione / l'ultimo addebito senza aliquota sulla riga / l'ultimo
--   pagamento / l'ultima scheda cliente (come l'upsert vero), segna
--   «presente» una riga come fa la riconciliazione. Controlla che il netto
--   IVA ricalcolato sia identico a quello salvato. Poi ANNULLA TUTTO.
--
-- ⚠️ DEVE FINIRE CON UN ERRORE ROSSO, ed e' giusto cosi':
--      ERROR: P0001: PROVA_OK — ...
--    Vuol dire: tutto permesso, niente salvato.
--   Qualunque ALTRO errore (per esempio «permission denied», «row-level
--   security», «PROVA_FALLITA …»): FERMARSI, copiare il messaggio intero,
--   scriverlo a Claude. Non e' stato salvato niente lo stesso.
-- Unico segno che resta: il contatore di hic_sync_log salta un numero
-- (il prossimo giro avra' un id in piu'). Innocuo.
-- Costo: letture per chiave primaria e un conteggio su ~10.700 prenotazioni
-- dentro la funzione del perimetro (la stessa che il giro chiama ogni volta).
-- ------------------------------------------------------------
do $$
declare
  v_log      bigint;
  v_id       bigint;
  v_pren     bigint[];
  v_prima    text;
  v_dopo     text;
begin
  -- PRIMA, con i pieni diritti di postgres: il netto IVA «giusto» di oggi
  -- per l'ultimo addebito che prende l'aliquota dalla categoria (si
  -- ricalcola qui, cosi' un'aliquota cambiata nel frattempo non inganna
  -- il confronto).
  select id into v_id
  from public.hic_addebiti
  where iva is null and categoria_num is not null
  order by id desc limit 1;
  if v_id is null then
    raise exception 'PROVA_FALLITA: nessun addebito con aliquota dalla categoria da provare';
  end if;
  update public.hic_addebiti set updated_at = updated_at where id = v_id;
  select concat_ws('|', aliquota_usata, origine_aliquota, imponibile, imposta)
    into v_prima
  from public.hic_addebiti where id = v_id;

  -- DA QUI in poi: nei panni di sync_hic.
  set local role sync_hic;

  -- perimetro clienti (Livello C)
  select prenotanti into v_pren from public.hic_clienti_perimetro(30);
  if coalesce(cardinality(v_pren), 0) = 0 then
    raise exception 'PROVA_FALLITA: hic_clienti_perimetro non vede nessun prenotante';
  end if;

  -- ogni tabella si vede (una regola mancante nasconde le righe, non da' errore)
  perform 1 from public.hic_prenotazioni limit 1;
  if not found then raise exception 'PROVA_FALLITA: hic_prenotazioni sembra vuota'; end if;
  perform 1 from public.hic_addebiti limit 1;
  if not found then raise exception 'PROVA_FALLITA: hic_addebiti sembra vuota'; end if;
  perform 1 from public.hic_pagamenti limit 1;
  if not found then raise exception 'PROVA_FALLITA: hic_pagamenti sembra vuota'; end if;
  perform 1 from public.hic_clienti limit 1;
  if not found then raise exception 'PROVA_FALLITA: hic_clienti sembra vuota'; end if;
  perform 1 from public.hic_sync_log limit 1;
  if not found then raise exception 'PROVA_FALLITA: hic_sync_log sembra vuota'; end if;
  perform 1 from public.hic_categorie_addebito limit 1;
  if not found then raise exception 'PROVA_FALLITA: hic_categorie_addebito sembra vuota'; end if;

  -- registro dei giri: apri_log() e chiudi_log()
  insert into public.hic_sync_log (esito, finestra_da, finestra_a)
  values ('in_corso', current_date, current_date)
  returning id into v_log;
  update public.hic_sync_log set esito = 'prova_73', finito_il = now() where id = v_log;

  -- prenotazioni: upsert su se stessa (Livello A)
  insert into public.hic_prenotazioni
  select * from public.hic_prenotazioni order by id desc limit 1
  on conflict (id) do update set updated_at = excluded.updated_at;

  -- addebiti: upsert su se stesso, con il netto IVA dalla categoria (Livello B)
  insert into public.hic_addebiti
  select * from public.hic_addebiti where id = v_id
  on conflict (id) do update set updated_at = excluded.updated_at;
  select concat_ws('|', aliquota_usata, origine_aliquota, imponibile, imposta)
    into v_dopo
  from public.hic_addebiti where id = v_id;
  if v_dopo is distinct from v_prima then
    raise exception 'PROVA_FALLITA: netto IVA diverso sull''addebito % (prima %, dopo %)', v_id, v_prima, v_dopo;
  end if;

  -- riconciliazione: segna presente/sparito (reconcilia_figlie)
  update public.hic_addebiti set presente_in_hic = presente_in_hic where id = v_id;

  -- pagamenti: upsert su se stesso + riconciliazione
  insert into public.hic_pagamenti
  select * from public.hic_pagamenti order by id desc limit 1
  on conflict (id) do update set updated_at = excluded.updated_at;
  update public.hic_pagamenti set presente_in_hic = presente_in_hic
  where id = (select max(id) from public.hic_pagamenti);

  -- schede clienti: upsert su se stessa (Livello C)
  insert into public.hic_clienti
  select * from public.hic_clienti order by id desc limit 1
  on conflict (id) do update set updated_at = excluded.updated_at;

  raise exception 'PROVA_OK — tutte le operazioni del giro sono permesse a sync_hic; niente e'' stato salvato (prenotanti visti: %)', cardinality(v_pren);
end
$$;


-- ------------------------------------------------------------
-- V1 — verifica: la stessa lettura del passo 0.
-- Salvare come: Migrazione_73_v1.csv
--
-- PREVISIONE:
--   tabelle_trovate = 6, tabelle_con_rls = come al passo 0,
--   contatore_log = 1, funzione_perimetro = sì, giri_in_corso = 0,
--   ruolo_esiste = 1, authenticator_membro = 1, regole_sync = 6.
-- ------------------------------------------------------------
select
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r'
      and c.relname in ('hic_prenotazioni','hic_addebiti','hic_pagamenti',
                        'hic_clienti','hic_sync_log','hic_categorie_addebito')) as tabelle_trovate,
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity
      and c.relname in ('hic_prenotazioni','hic_addebiti','hic_pagamenti',
                        'hic_clienti','hic_sync_log','hic_categorie_addebito')) as tabelle_con_rls,
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'S'
      and c.relname = 'hic_sync_log_id_seq') as contatore_log,
  case when to_regprocedure('public.hic_clienti_perimetro(integer)') is not null
       then 'sì' else 'no' end as funzione_perimetro,
  (select count(*) from public.hic_sync_log
    where esito = 'in_corso' and iniziato_il > now() - interval '2 hours') as giri_in_corso,
  (select count(*) from pg_roles where rolname = 'sync_hic') as ruolo_esiste,
  (select count(*) from pg_auth_members m
     join pg_roles r on r.oid = m.roleid
     join pg_roles a on a.oid = m.member
    where r.rolname = 'sync_hic' and a.rolname = 'authenticator') as authenticator_membro,
  (select count(*) from pg_policies
    where schemaname = 'public' and roles @> array['sync_hic']::name[]) as regole_sync;


-- ------------------------------------------------------------
-- V2 — verifica: TUTTO quello che sync_hic puo' toccare in public,
--      uno per uno (compreso quello che arriva da PUBLIC, cioe' «tutti»).
-- Salvare come: Migrazione_73_v2.csv
-- Colonne: tipo, nome, cosa_puo_fare
--
-- PREVISIONE:
--   6 tabelle: hic_addebiti, hic_clienti, hic_pagamenti, hic_prenotazioni,
--     hic_sync_log con «leggere inserire aggiornare»; hic_categorie_addebito
--     con «leggere». NESSUNA con «cancellare».
--   1 sequenza: hic_sync_log_id_seq.
--   funzioni: hic_clienti_perimetro, e forse crea_ordine_bordo (se dalla
--     72 e' rimasta eseguibile da PUBLIC: la stessa che puo' usare chiunque
--     senza login, quindi non apre niente di nuovo).
--   ⚠️ Se compare un'ALTRA tabella o un'altra funzione: scrivere a Claude
--      (vorrebbe dire un diritto dato a PUBLIC che la 72 non ha visto).
-- ------------------------------------------------------------
select 'tabella' as tipo,
       c.relname as nome,
       concat_ws(' ',
         case when has_table_privilege('sync_hic', c.oid, 'SELECT') then 'leggere' end,
         case when has_table_privilege('sync_hic', c.oid, 'INSERT') then 'inserire' end,
         case when has_table_privilege('sync_hic', c.oid, 'UPDATE') then 'aggiornare' end,
         case when has_table_privilege('sync_hic', c.oid, 'DELETE') then 'cancellare' end,
         case when has_table_privilege('sync_hic', c.oid, 'TRUNCATE') then 'svuotare' end) as cosa_puo_fare
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind in ('r', 'p', 'v', 'm', 'f')
  and has_table_privilege('sync_hic', c.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')
union all
select 'sequenza', c.relname, 'usare'
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind = 'S'
  and case when c.relkind = 'S'
           then has_sequence_privilege('sync_hic', c.oid, 'USAGE, SELECT, UPDATE')
           else false end
union all
select 'funzione', p.oid::regprocedure::text, 'eseguire'
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.prokind in ('f', 'p')
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
  and not exists (select 1 from pg_depend e
                  where e.classid = 'pg_proc'::regclass
                    and e.objid = p.oid
                    and e.deptype = 'e')
  and has_function_privilege('sync_hic', p.oid, 'EXECUTE')
order by 1, 2;
