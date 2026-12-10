-- ============================================================
-- MIGRAZIONE 75 — FIRMA PIN: CHI FIRMA SOLTANTO NON ALZA LA POSTAZIONE
-- 10 dicembre 2026
--
-- IL PROBLEMA:
--   ogni PIN inserito rilascia lo stesso gettone, sia per «Entra con PIN»
--   (la postazione si alza) sia per una firma sola (chiusura di cassa,
--   trasferimento, annullamento, unione clienti, richiesta evento).
--   Oggi non fa danni. Ma nei prossimi blocchi le tabelle guarderanno se
--   c'e' un'elevazione aperta: una firma lascerebbe la postazione alzata
--   per qualche minuto, senza barra e senza che nessuno lo veda.
--
-- COSA FA (disegno confermato da Florestano il 10/12):
--   1. pin_gettoni distingue «firma» da «elevazione». I gettoni gia'
--      presenti valgono come elevazione.
--   2. Nel gettone si scrive anche la SESSIONE del login (il dispositivo
--      dove e' stato messo il PIN).
--   3. Funzione nuova apri_firma, accanto ad apri_elevazione. Il lavoro
--      sta in una copia sola, pin_apri_gettone (regola 31).
--      apri_elevazione si chiama e risponde ESATTAMENTE come prima:
--      le pagine gia' aperte continuano a funzionare.
--   4. Funzione di controllo unica per i blocchi dopo, livello_accesso:
--      permesso del login OPPURE elevazione aperta su QUESTO dispositivo.
--      Mai la firma. La voce «utenti» solo col login vero.
--
-- SE LA SESSIONE MANCA nel gettone di accesso: il PIN funziona lo stesso
--   (firme ed Eventi come oggi), ma quell'elevazione NON vale per le
--   tabelle. Si rifiuta, non si allarga in silenzio.
--
-- COSA NON FA:
--   - nessuna tabella usa ancora livello_accesso: in sala e in reception
--     non cambia niente;
--   - non tocca firmatario: accetta gia' tutti e due i gettoni;
--   - non tocca chiudi_elevazione, pin_controlla, verify_pin_utente;
--   - non cambia le pagine. Finche' non arrivano quelle nuove, anche chi
--     firma soltanto riceve un gettone «elevazione», come oggi. Percio'
--     le pagine vanno in produzione PRIMA del blocco Stipendi.
--
-- PASSI:
--   0    sola lettura, PUNTO D'ARRESTO: quello che la migrazione presuppone
--   S    sola lettura: quali passi sono gia' passati (quando serve)
--   1-2  le due colonne nuove di pin_gettoni
--   3-4  sessione_login (interna)
--   5-6  pin_apri_gettone (interna): l'unica copia
--   7    apri_elevazione, riscritta sopra la copia unica
--   8-10 apri_firma
--   11-13 livello_accesso
--   14   notify pgrst
--   15   PROVA con gettoni finti, poi annulla tutto.
--        DEVE finire con l'errore «PROVA_OK».
--   V1-V2 verifiche; V3 dopo aver messo il PIN nell'app
--
-- COME SI TORNA INDIETRO: rieseguire il PASSO 7 della migrazione 60
--   (apri_elevazione di prima). Le colonne e le funzioni nuove restano
--   li' senza che nessuno le usi.
--
-- Tutti i passi sono ripetibili. Si esegue UN PASSO ALLA VOLTA, in ordine.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: quello che la migrazione presuppone
-- Salvare come: Migrazione_75_p0.csv
-- Costo: trascurabile (cataloghi, e poche decine di righe di profili)
--
-- DEVE SUCCEDERE: 6 righe, tutte con esito «ok».
-- Nella riga 6 non si conta la vecchia voce «cassa» (livelli full/light):
--   la migrazione 28 l'ha divisa in cassa_reception e cassa_ristorante e
--   nessuna pagina la chiede piu'. Il primo passo 0 (10/12) ne ha trovate
--   3 ancora scritte nei permessi personali: innocue, non si toccano.
-- ⛔ PUNTO D'ARRESTO: se anche una sola riga dice «FERMATI», fermarsi e
--   mandare il CSV a Claude.
-- ------------------------------------------------------------
select c.n, c.controllo, c.trovato, c.atteso,
       case when c.trovato = c.atteso then 'ok' else 'FERMATI' end as esito
from (
  select 1 as n, 'colonne di pin_gettoni usate dalla migrazione' as controllo,
         (select count(*) from information_schema.columns
           where table_schema = 'public' and table_name = 'pin_gettoni'
             and column_name in ('id','postazione_id','firmatario_id','creato_il','scade_il','chiuso_il'))::text as trovato,
         '6' as atteso
  union all
  select 2, 'funzioni del PIN e dei permessi presenti, tutte del proprietario (definer)',
         (select count(*) from pg_proc p
           where p.prosecdef
             and p.oid in (to_regprocedure('public.apri_elevazione(uuid,text)'),
                           to_regprocedure('public.chiudi_elevazione(uuid)'),
                           to_regprocedure('public.firmatario(uuid)'),
                           to_regprocedure('public.pin_controlla(uuid,text)'),
                           to_regprocedure('public.permesso_utente(uuid,text)')))::text, '5'
  union all
  select 3, 'risposta di apri_elevazione (deve restare identica)',
         coalesce(pg_get_function_result(to_regprocedure('public.apri_elevazione(uuid,text)')), '(manca)'),
         'TABLE(user_id uuid, nome text, role text, permissions jsonb, gettone uuid, scadenza timestamp with time zone)'
  union all
  select 4, 'auth.uid() e auth.jwt() presenti',
         (select count(*) from pg_proc p
           where p.oid in (to_regprocedure('auth.uid()'), to_regprocedure('auth.jwt()')))::text, '2'
  union all
  select 5, 'elenco delle sessioni di login (serve alla verifica V3)',
         coalesce(to_regclass('auth.sessions')::text, '(manca)'), 'auth.sessions'
  union all
  select 6, 'permessi con un livello diverso da none, read, write (esclusa la vecchia voce cassa)',
         ((select count(*) from public.permessi_ruolo pr, jsonb_each_text(pr.permessi) e
            where e.key <> 'cassa' and (e.value is null or e.value not in ('none','read','write')))
          +
          (select count(*)
             from (select up.permissions from public.user_profiles up
                    where jsonb_typeof(up.permissions) = 'object' offset 0) q,
                  jsonb_each_text(q.permissions) e
            where e.key <> 'cassa' and (e.value is null or e.value not in ('none','read','write'))))::text, '0'
) c
order by c.n;


-- ------------------------------------------------------------
-- STATO — sola lettura: quali passi sono gia' passati
-- Non e' obbligatoria: serve se ci si interrompe a meta'.
-- Prima del passo 1: tutto «no». Alla fine: tutto «sì».
-- ------------------------------------------------------------
select
  case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'pin_gettoni' and column_name = 'tipo') then 'sì' else 'no' end as passo_1,
  case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'pin_gettoni' and column_name = 'sessione') then 'sì' else 'no' end as passo_2,
  case when to_regprocedure('public.sessione_login()') is not null then 'sì' else 'no' end as passo_3,
  case when to_regprocedure('public.pin_apri_gettone(uuid,text,text)') is not null then 'sì' else 'no' end as passo_5,
  case when exists (select 1 from pg_proc p where p.oid = to_regprocedure('public.apri_elevazione(uuid,text)') and p.prosrc like '%pin_apri_gettone%') then 'sì' else 'no' end as passo_7,
  case when to_regprocedure('public.apri_firma(uuid,text)') is not null then 'sì' else 'no' end as passo_8,
  case when to_regprocedure('public.livello_accesso(text)') is not null then 'sì' else 'no' end as passo_11;


-- ------------------------------------------------------------
-- PASSO 1 — il tipo del gettone. Quelli gia' presenti: «elevazione».
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter table public.pin_gettoni
  add column if not exists tipo text not null default 'elevazione'
  constraint pin_gettoni_tipo_check check (tipo in ('firma', 'elevazione'));


-- ------------------------------------------------------------
-- PASSO 2 — la sessione del login, cioe' il dispositivo dove e' stato
-- messo il PIN. Vuota = non si conosce (regola 61): quel gettone non
-- varra' mai per le tabelle.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter table public.pin_gettoni
  add column if not exists sessione text;


-- ------------------------------------------------------------
-- PASSO 3 — la sessione di chi sta chiamando. Interna.
-- Resta la stessa quando l'app rinnova il gettone di accesso; cambia a
-- ogni nuovo login. null se il dato non c'e'.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.sessione_login()
returns text
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select nullif(btrim(auth.jwt() ->> 'session_id'), '');
$fn$;


-- ------------------------------------------------------------
-- PASSO 4 — sessione_login e' interna: chiusa a tutti
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.sessione_login() from public, anon, authenticated;


-- ------------------------------------------------------------
-- PASSO 5 — controlla il PIN e rilascia il gettone. Interna.
-- E' il corpo di apri_elevazione della migrazione 60, con in piu' il
-- tipo e la sessione. PIN sbagliato: nessuna riga, come prima.
-- Durata = Impostazioni (elevazione_minuti), ripiego 5, per tutti e due.
-- Deve succedere: «Success. No rows returned».
-- Se compare l'avviso «destructive operations» (per la parola delete):
-- e' atteso, premere Run.
-- ------------------------------------------------------------
create or replace function public.pin_apri_gettone(p_user_id uuid, p_pin text, p_tipo text)
returns table(user_id uuid, nome text, role text, permissions jsonb, gettone uuid, scadenza timestamptz)
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $fn$
declare
  v_id uuid;
  v_minuti integer;
  v_scade timestamptz;
  v_gettone uuid;
begin
  if auth.uid() is null then
    raise exception 'Non autenticato.';
  end if;

  v_id := public.pin_controlla(p_user_id, p_pin);
  if v_id is null then
    return;
  end if;

  select rs.elevazione_minuti into v_minuti from public.restaurant_settings rs limit 1;
  if v_minuti is null or v_minuti <= 0 then
    v_minuti := 5;
  end if;
  v_scade := now() + make_interval(mins => v_minuti);

  -- pulizia: i gettoni scaduti da piu' di un giorno non servono piu'
  delete from public.pin_gettoni pg where pg.scade_il < now() - interval '1 day';

  insert into public.pin_gettoni (postazione_id, firmatario_id, scade_il, tipo, sessione)
    values (auth.uid(), v_id, v_scade, p_tipo, public.sessione_login())
    returning id into v_gettone;

  return query
    select up.id, coalesce(up.display_name, up.first_name || ' ' || up.last_name), up.role, up.permissions, v_gettone, v_scade
    from public.user_profiles up
    where up.id = v_id;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 6 — pin_apri_gettone e' interna: chiusa a tutti
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.pin_apri_gettone(uuid, text, text) from public, anon, authenticated;


-- ------------------------------------------------------------
-- PASSO 7 — apri_elevazione: stessa chiamata, stessa risposta, stessi
-- diritti di prima («create or replace» non li tocca).
-- Alza la postazione: la usano «Entra con PIN», Estendi, prenotazioni.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.apri_elevazione(p_user_id uuid, p_pin text)
returns table(user_id uuid, nome text, role text, permissions jsonb, gettone uuid, scadenza timestamptz)
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $fn$
begin
  return query
    select g.user_id, g.nome, g.role, g.permissions, g.gettone, g.scadenza
    from public.pin_apri_gettone(p_user_id, p_pin, 'elevazione') g;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 8 — apri_firma: il PIN per UNA operazione. Risponde come
-- apri_elevazione, ma il gettone non alza la postazione.
-- La chiameranno le pagine nuove.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.apri_firma(p_user_id uuid, p_pin text)
returns table(user_id uuid, nome text, role text, permissions jsonb, gettone uuid, scadenza timestamptz)
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $fn$
begin
  return query
    select g.user_id, g.nome, g.role, g.permissions, g.gettone, g.scadenza
    from public.pin_apri_gettone(p_user_id, p_pin, 'firma') g;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 9 — apri_firma: tolta a chi non ha il login
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.apri_firma(uuid, text) from public, anon;


-- ------------------------------------------------------------
-- PASSO 10 — apri_firma: data a chi ha il login
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function public.apri_firma(uuid, text) to authenticated;


-- ------------------------------------------------------------
-- PASSO 11 — IL controllo dei permessi per le tabelle, in una copia
-- sola: 'write', 'read' o 'none' per la voce chiesta.
-- Vale il livello piu' alto fra:
--   - il permesso di chi ha fatto il login;
--   - il permesso di chi ha un'ELEVAZIONE aperta, non chiusa e non
--     scaduta, con questo login e su QUESTO dispositivo.
-- Mai la firma. Mai un gettone senza sessione.
-- ⚠️ «utenti» guarda solo il login: e' la voce loginReale di FEATURES
--   (AuthContext.jsx). Se un'altra voce diventa loginReale, va aggiunta
--   anche qui.
-- Nelle regole di accesso si usera' fra parentesi con select davanti,
-- cosi' il database la calcola una volta sola e non per ogni riga:
--   (select public.livello_accesso('stipendi')) = 'write'
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.livello_accesso(p_chiave text)
returns text
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_login uuid := auth.uid();
  v_sessione text;
  v_livelli text[];
begin
  if v_login is null then
    return 'none';
  end if;

  v_livelli := array[public.permesso_utente(v_login, p_chiave)];

  if p_chiave is distinct from 'utenti' then
    v_sessione := public.sessione_login();
    if v_sessione is not null then
      v_livelli := v_livelli || array(
        select public.permesso_utente(g.firmatario_id, p_chiave)
        from public.pin_gettoni g
        where g.tipo = 'elevazione'
          and g.postazione_id = v_login
          and g.sessione = v_sessione
          and g.chiuso_il is null
          and g.scade_il > now()
      );
    end if;
  end if;

  if 'write' = any (v_livelli) then
    return 'write';
  end if;
  if 'read' = any (v_livelli) then
    return 'read';
  end if;
  return 'none';
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 12 — livello_accesso: tolta a chi non ha il login
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.livello_accesso(text) from public, anon;


-- ------------------------------------------------------------
-- PASSO 13 — livello_accesso: data a chi ha il login (dice solo il
-- proprio livello, non quello degli altri)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function public.livello_accesso(text) to authenticated;


-- ------------------------------------------------------------
-- PASSO 14 — l'API rilegge le funzioni
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- PASSO 15 — PROVA con gettoni finti, poi annullata
-- Prende un login che non vede Stipendi ne' Utenti App e un super admin,
-- scrive gettoni finti (nessun PIN vero viene letto o cambiato) e
-- controlla 9 casi nei panni di quel login. Poi rifiuta tutto con un
-- errore voluto: NIENTE resta salvato.
--
-- DEVE SUCCEDERE: un errore rosso che contiene
--   «PROVA_OK — 9 casi su 9; niente e' stato salvato»
-- ⛔ Se il messaggio e' un altro (PROVA_FALLITA, permission denied, o
--   anche «Success»): FERMARSI e mandarlo a Claude.
-- ------------------------------------------------------------
do $$
declare
  v_login uuid;
  v_capo uuid;
  v_firma uuid;
  r record;
  v_esce text;
  v_casi integer := 0;
begin
  select up.id into v_login
    from public.user_profiles up
    where up.is_active is not false
      and public.permesso_utente(up.id, 'stipendi') = 'none'
      and public.permesso_utente(up.id, 'utenti') = 'none'
    order by up.id limit 1;
  select up.id into v_capo
    from public.user_profiles up
    where up.is_active is not false and up.role = 'super_admin'
    order by up.id limit 1;
  if v_login is null or v_capo is null then
    raise exception 'PROVA_FALLITA: non trovo un login senza Stipendi o un super admin attivo';
  end if;

  insert into public.pin_gettoni (postazione_id, firmatario_id, scade_il, chiuso_il, tipo, sessione) values
    (v_login, v_capo, now() + interval '5 minutes', null,  'elevazione', 'prova75-aperta'),
    (v_login, v_capo, now() - interval '1 minute',  null,  'elevazione', 'prova75-scaduta'),
    (v_login, v_capo, now() + interval '5 minutes', now(), 'elevazione', 'prova75-chiusa'),
    (v_login, v_capo, now() + interval '5 minutes', null,  'elevazione', null);
  insert into public.pin_gettoni (postazione_id, firmatario_id, scade_il, tipo, sessione)
    values (v_login, v_capo, now() + interval '5 minutes', 'firma', 'prova75-firma')
    returning id into v_firma;

  -- caso 1: la firma vale ancora per dire CHI ha firmato
  perform set_config('request.jwt.claims', json_build_object('sub', v_login, 'role', 'authenticated', 'session_id', 'prova75-firma')::text, true);
  if public.firmatario(v_firma) is distinct from v_capo then
    raise exception 'PROVA_FALLITA: firmatario non riconosce il gettone di firma';
  end if;
  v_casi := v_casi + 1;

  -- casi 2-9: nei panni di chi ha il login
  set local role authenticated;
  for r in
    select * from (values
      ('elevazione aperta, questo dispositivo', 'prova75-aperta',  'stipendi', 'write'),
      ('elevazione aperta, voce Utenti App',    'prova75-aperta',  'utenti',   'none'),
      ('altro dispositivo, stesso login',       'prova75-altro',   'stipendi', 'none'),
      ('solo firma',                            'prova75-firma',   'stipendi', 'none'),
      ('elevazione scaduta',                    'prova75-scaduta', 'stipendi', 'none'),
      ('elevazione chiusa',                     'prova75-chiusa',  'stipendi', 'none'),
      ('login senza dato di sessione',          null,              'stipendi', 'none'),
      ('login con sessione vuota',              '',                'stipendi', 'none')
    ) as t(caso, sessione, voce, atteso)
  loop
    perform set_config('request.jwt.claims', json_build_object('sub', v_login, 'role', 'authenticated', 'session_id', r.sessione)::text, true);
    v_esce := public.livello_accesso(r.voce);
    if v_esce is distinct from r.atteso then
      raise exception 'PROVA_FALLITA: caso «%»: atteso %, uscito %', r.caso, r.atteso, v_esce;
    end if;
    v_casi := v_casi + 1;
  end loop;

  raise exception 'PROVA_OK — % casi su 9; niente e'' stato salvato', v_casi;
end
$$;


-- ------------------------------------------------------------
-- V1 — le funzioni e chi puo' chiamarle
-- Salvare come: Migrazione_75_v1.csv
-- DEVE SUCCEDERE: 6 righe
--   apri_elevazione   definer sì   login sì   senza login no
--   apri_firma        definer sì   login sì   senza login no
--   firmatario        definer sì   login no   senza login no
--   livello_accesso   definer sì   login sì   senza login no
--   pin_apri_gettone  definer sì   login no   senza login no
--   sessione_login    definer sì   login no   senza login no
-- ------------------------------------------------------------
select p.proname as funzione,
       case when p.prosecdef then 'sì' else 'no' end as definer,
       case when has_function_privilege('authenticated', p.oid, 'execute') then 'sì' else 'no' end as con_login,
       case when has_function_privilege('anon', p.oid, 'execute') then 'sì' else 'no' end as senza_login
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and p.proname in ('apri_elevazione', 'apri_firma', 'firmatario', 'livello_accesso', 'pin_apri_gettone', 'sessione_login')
order by 1;


-- ------------------------------------------------------------
-- V2 — la tabella dei gettoni
-- Salvare come: Migrazione_75_v2.csv
-- DEVE SUCCEDERE: 1 riga
--   colonne_nuove 2 · regola_sul_tipo 1 · rls sì · leggibile_dal_login no
--   · gettoni_di_prova_rimasti 0
-- ------------------------------------------------------------
select
  (select count(*) from information_schema.columns
    where table_schema = 'public' and table_name = 'pin_gettoni' and column_name in ('tipo', 'sessione')) as colonne_nuove,
  (select count(*) from pg_constraint k
    where k.conrelid = 'public.pin_gettoni'::regclass and k.contype = 'c' and pg_get_constraintdef(k.oid) like '%tipo%') as regola_sul_tipo,
  (select case when c.relrowsecurity then 'sì' else 'no' end from pg_class c where c.oid = 'public.pin_gettoni'::regclass) as rls,
  case when has_table_privilege('authenticated', 'public.pin_gettoni', 'select') then 'sì' else 'no' end as leggibile_dal_login,
  (select count(*) from public.pin_gettoni g where g.sessione like 'prova75-%') as gettoni_di_prova_rimasti;


-- ------------------------------------------------------------
-- V3 — il dato della sessione arriva davvero? (si fa DOPO aver usato
-- il PIN nell'app: dal SQL Editor non c'e' un login)
--
-- Prima, nell'app: ricaricare la pagina, «Entra con PIN», poi Estendi
-- (di nuovo il PIN), poi Torna al base. Se c'e' un secondo dispositivo
-- con lo stesso login, fare «Entra con PIN» anche li'.
-- Salvare come: Migrazione_75_v3.csv
--
-- DEVE SUCCEDERE: almeno 2 righe degli ultimi 30 minuti, tutte con
--   tipo «elevazione», ha_sessione «sì», sessione_vera «sì».
--   Le due del primo dispositivo: stesso numero in dispositivo, chiuso «sì».
--   Il secondo dispositivo, se usato: numero diverso, chiuso «no».
--   Contano solo le righe nate da questa prova (guardare l'ora): un PIN
--   messo prima del passo 7 ha per forza ha_sessione «no».
-- ⛔ Se in quelle righe ha_sessione o sessione_vera e' «no»: FERMARSI e
--   mandare il CSV a Claude. L'app funziona come prima, ma i blocchi dopo non si possono
--   costruire cosi'.
-- ------------------------------------------------------------
select to_char(g.creato_il at time zone 'Europe/Rome', 'HH24:MI:SS') as ora,
       g.tipo,
       case when g.sessione is not null then 'sì' else 'no' end as ha_sessione,
       case when exists (select 1 from auth.sessions s
                          where s.id::text = g.sessione and s.user_id = g.postazione_id)
            then 'sì' else 'no' end as sessione_vera,
       dense_rank() over (order by g.sessione) as dispositivo,
       case when g.chiuso_il is not null then 'sì' else 'no' end as chiuso
from public.pin_gettoni g
where g.creato_il > now() - interval '30 minutes'
order by g.creato_il;
