-- ============================================================
-- MIGRAZIONE 70 — LE VISTE HIC E DEI COPERTI NON SI LEGGONO PIÙ SENZA LOGIN
-- 30 novembre 2026
--
-- COSA SI È SCOPERTO (passo 0 della 69 e lettura G3 del 30/11):
--   altre tre viste, di proprietà di postgres e senza
--   «security_invoker», si leggevano con la sola chiave pubblica
--   dell'app, senza login:
--   * hic_v_prenotazioni (27 colonne): soggiorni dell'albergo con il
--     NOME DELL'OSPITE, date, canale, importi lordo/netto;
--   * hic_v_righe (22 colonne): righe di addebito con descrizione e
--     importi;
--   * covers_summary (9 colonne): coperti per giorno e turno, nessun
--     dato personale.
--   In più cinque funzioni «di chi chiama» che leggono le due viste HiC
--   erano eseguibili da chi non ha fatto il login: hic_pren,
--   hic_occupazione, hic_righe, hic_eventi_da_rivedere,
--   hic_eventi_da_rivedere_conteggio.
--
-- DECISIONE (Florestano, 30/11, «decidi tu» sulle viste aperte):
--   * le pagine HiC usano quelle funzioni COL LOGIN: per le due viste
--     HiC e le cinque funzioni si toglie SOLO l'accesso senza login,
--     chi ha fatto il login continua come prima;
--   * covers_summary non la usa nessuno (grep 30/11): si chiude del
--     tutto, come la 69.
--   * Alle viste HiC NON si mette «security_invoker»: farebbe passare
--     le pagine dalle regole di accesso di ogni tabella HiC sottostante,
--     che non sono state lette. Si valuterà a parte.
--
-- ⚠️ Un diritto dato a PUBLIC vale anche per anon: togliere solo ad
--    anon non basterebbe. Per questo, PRIMA si dà il diritto per nome
--    a authenticated e service_role (passi 3 e 5), POI lo si toglie a
--    public e anon (passi 4 e 6). L'ordine conta: eseguire 3 prima di 4
--    e 5 prima di 6, altrimenti le pagine HiC restano senza dati fino
--    al passo successivo.
--
-- PASSI:
--   0  sola lettura, PUNTO D'ARRESTO
--   1  covers_summary: via ogni diritto ad anon e authenticated
--   2  covers_summary: security_invoker
--   3  viste HiC: lettura data per nome a authenticated e service_role
--   4  viste HiC: via ogni diritto a public e anon
--   5  cinque funzioni: esecuzione data per nome a authenticated e service_role
--   6  cinque funzioni: esecuzione tolta a public e anon
--   7  notify pgrst
--   V1 verifica
--
-- COSA NON FA: non cancella niente; non tocca le tabelle HiC né la loro
-- RLS; non cambia cosa vede chi ha fatto il login. Tutti i passi sono
-- ripetibili. Si esegue UN PASSO ALLA VOLTA, in ordine.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: le tre viste e le cinque funzioni, oggi.
-- Salvare come: Migrazione_70_p0.csv
--
-- PREVISIONE: 8 righe.
--   3 viste: anon = sì, authenticated = sì.
--   5 funzioni: anon = sì, authenticated = sì.
--
-- ⛔ PUNTO D'ARRESTO: FERMARSI e scrivere a Claude se le righe non sono
--    8 (una vista o una funzione manca, o ha argomenti diversi).
--    Se qualche riga ha già anon = no, va bene: il passo è già passato.
-- ------------------------------------------------------------
select 'vista' as tipo,
       c.relname as nome,
       case when has_table_privilege('anon', c.oid, 'SELECT') then 'sì' else 'no' end as anon,
       case when has_table_privilege('authenticated', c.oid, 'SELECT') then 'sì' else 'no' end as authenticated
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname in ('covers_summary', 'hic_v_prenotazioni', 'hic_v_righe')
union all
select 'funzione',
       p.oid::regprocedure::text,
       case when has_function_privilege('anon', p.oid, 'EXECUTE') then 'sì' else 'no' end,
       case when has_function_privilege('authenticated', p.oid, 'EXECUTE') then 'sì' else 'no' end
from pg_proc p
where p.oid in ('public.hic_pren(date,date,text)'::regprocedure,
                'public.hic_occupazione(date,date)'::regprocedure,
                'public.hic_righe(date,date,text,text)'::regprocedure,
                'public.hic_eventi_da_rivedere(date,date,text,integer,integer)'::regprocedure,
                'public.hic_eventi_da_rivedere_conteggio(date,date,text)'::regprocedure)
order by 1 desc, 2;


-- ------------------------------------------------------------
-- PASSO 1 — covers_summary: nessuno la usa, nessun diritto.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke all on table public.covers_summary from public, anon, authenticated;


-- ------------------------------------------------------------
-- PASSO 2 — covers_summary legge con le regole di chi chiama.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter view public.covers_summary set (security_invoker = true);


-- ------------------------------------------------------------
-- PASSO 3 — viste HiC: lettura data PER NOME a chi ha il login e al
--           sync (service_role). Prima del passo 4.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant select on table public.hic_v_prenotazioni, public.hic_v_righe to authenticated, service_role;


-- ------------------------------------------------------------
-- PASSO 4 — viste HiC: via ogni diritto a public e anon.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke all on table public.hic_v_prenotazioni, public.hic_v_righe from public, anon;


-- ------------------------------------------------------------
-- PASSO 5 — le cinque funzioni: esecuzione data PER NOME a chi ha il
--           login e al sync. Prima del passo 6.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function
  public.hic_pren(date, date, text),
  public.hic_occupazione(date, date),
  public.hic_righe(date, date, text, text),
  public.hic_eventi_da_rivedere(date, date, text, integer, integer),
  public.hic_eventi_da_rivedere_conteggio(date, date, text)
to authenticated, service_role;


-- ------------------------------------------------------------
-- PASSO 6 — le cinque funzioni: esecuzione tolta a public e anon.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function
  public.hic_pren(date, date, text),
  public.hic_occupazione(date, date),
  public.hic_righe(date, date, text, text),
  public.hic_eventi_da_rivedere(date, date, text, integer, integer),
  public.hic_eventi_da_rivedere_conteggio(date, date, text)
from public, anon;


-- ------------------------------------------------------------
-- PASSO 7 — l'interfaccia del database rilegge lo schema.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- V1 — verifica: la stessa lettura del passo 0, più l'opzione.
-- Salvare come: Migrazione_70_V1.csv
--
-- PREVISIONE: 8 righe.
--   covers_summary     : anon no, authenticated no, invoker sì.
--   hic_v_prenotazioni : anon no, authenticated SÌ, invoker no.
--   hic_v_righe        : anon no, authenticated SÌ, invoker no.
--   le 5 funzioni      : anon no, authenticated SÌ, invoker «—».
-- ------------------------------------------------------------
select 'vista' as tipo,
       c.relname as nome,
       case when has_table_privilege('anon', c.oid, 'SELECT') then 'sì' else 'no' end as anon,
       case when has_table_privilege('authenticated', c.oid, 'SELECT') then 'sì' else 'no' end as authenticated,
       case when coalesce(array_to_string(c.reloptions, ','), '') ilike '%security_invoker=true%'
            then 'sì' else 'no' end as invoker
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname in ('covers_summary', 'hic_v_prenotazioni', 'hic_v_righe')
union all
select 'funzione',
       p.oid::regprocedure::text,
       case when has_function_privilege('anon', p.oid, 'EXECUTE') then 'sì' else 'no' end,
       case when has_function_privilege('authenticated', p.oid, 'EXECUTE') then 'sì' else 'no' end,
       '—'
from pg_proc p
where p.oid in ('public.hic_pren(date,date,text)'::regprocedure,
                'public.hic_occupazione(date,date)'::regprocedure,
                'public.hic_righe(date,date,text,text)'::regprocedure,
                'public.hic_eventi_da_rivedere(date,date,text,integer,integer)'::regprocedure,
                'public.hic_eventi_da_rivedere_conteggio(date,date,text)'::regprocedure)
order by 1 desc, 2;
