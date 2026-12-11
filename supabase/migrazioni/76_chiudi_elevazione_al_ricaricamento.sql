-- ============================================================
-- MIGRAZIONE 76 — CHIUDERE L'ELEVAZIONE QUANDO SI RICARICA LA PAGINA
-- 10 dicembre 2026
--
-- IL PROBLEMA:
--   «Entra con PIN» vive in due posti: la barra «Attivo come …» nella
--   pagina e il gettone nel database. Se si ricarica la pagina la barra
--   sparisce, ma il gettone resta aperto fino alla scadenza. Oggi non fa
--   danni. Nei prossimi blocchi le tabelle guarderanno il gettone: quel
--   dispositivo resterebbe alzato senza che nessuno lo veda.
--   La pagina ricaricata non puo' chiuderlo con chiudi_elevazione: quella
--   vuole il numero del gettone, che stava nella memoria della pagina.
--
-- DECISIONE di Florestano (10/12): sì, al ricaricamento l'app chiude
--   l'elevazione rimasta aperta.
--
-- COSA FA:
--   una funzione nuova, chiudi_elevazioni_sessione(), senza parametri.
--   Chiude le elevazioni ancora aperte di QUESTO login su QUESTO
--   dispositivo (sessione_login, migrazione 75) e dice quante ne ha chiuse.
--
-- COSA NON TOCCA:
--   - le firme: un salvataggio firmato in corso non si perde;
--   - gli altri dispositivi con lo stesso login;
--   - i gettoni gia' chiusi o gia' scaduti: la loro storia resta com'e';
--   - i gettoni senza sessione: per le tabelle non valgono comunque
--     (livello_accesso), e non si sa di quale dispositivo siano;
--   - chiudi_elevazione, apri_elevazione, apri_firma, livello_accesso.
--
-- COSA CAMBIA IN SALA E IN RECEPTION: niente, finche' non arrivano le
--   pagine nuove. Nessuno chiama ancora questa funzione.
--
-- PASSI:
--   0    sola lettura, PUNTO D'ARRESTO: quello che la migrazione presuppone
--   S    sola lettura: quali passi sono gia' passati (quando serve)
--   1    la funzione
--   2-3  chi puo' chiamarla
--   4    notify pgrst
--   5    PROVA con gettoni finti, poi annulla tutto.
--        DEVE finire con l'errore «PROVA_OK».
--   V1-V2 verifiche
--
-- COME SI TORNA INDIETRO: non serve. Se le pagine non la chiamano, la
--   funzione resta li' senza effetto.
--
-- Tutti i passi sono ripetibili. Si esegue UN PASSO ALLA VOLTA, in ordine.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: quello che la migrazione presuppone
-- Salvare come: Migrazione_76_p0.csv
-- Costo: trascurabile (solo cataloghi)
--
-- DEVE SUCCEDERE: 4 righe, tutte con esito «ok».
-- ⛔ PUNTO D'ARRESTO: se anche una sola riga dice «FERMATI», fermarsi e
--   mandare il CSV a Claude. (Se si ripete il passo 0 DOPO il passo 1, la
--   riga 4 resta «ok»: riconosce la funzione di questa migrazione.)
-- ------------------------------------------------------------
select c.n, c.controllo, c.trovato, c.atteso,
       case when c.trovato = c.atteso then 'ok' else 'FERMATI' end as esito
from (
  select 1 as n, 'colonne di pin_gettoni usate dalla migrazione' as controllo,
         (select count(*) from information_schema.columns
           where table_schema = 'public' and table_name = 'pin_gettoni'
             and column_name in ('id','postazione_id','tipo','sessione','scade_il','chiuso_il'))::text as trovato,
         '6' as atteso
  union all
  select 2, 'funzioni della migrazione 75 presenti, del proprietario (definer)',
         (select count(*) from pg_proc p
           where p.prosecdef
             and p.oid in (to_regprocedure('public.sessione_login()'),
                           to_regprocedure('public.livello_accesso(text)')))::text, '2'
  union all
  select 3, 'tipi ammessi per un gettone: firma ed elevazione',
         (select count(*) from pg_constraint k
           where k.conrelid = to_regclass('public.pin_gettoni') and k.contype = 'c'
             and pg_get_constraintdef(k.oid) like '%firma%'
             and pg_get_constraintdef(k.oid) like '%elevazione%')::text, '1'
  union all
  select 4, 'funzioni con lo stesso nome che NON sono di questa migrazione',
         (select count(*) from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname = 'chiudi_elevazioni_sessione'
             and p.prosrc not like '%sessione_login%')::text, '0'
) c
order by c.n;


-- ------------------------------------------------------------
-- STATO — sola lettura: quali passi sono gia' passati
-- Non e' obbligatoria: serve se ci si interrompe a meta'.
-- Prima del passo 1: «no», «no». Dopo il passo 3: «sì», «sì».
-- ------------------------------------------------------------
select
  case when to_regprocedure('public.chiudi_elevazioni_sessione()') is not null then 'sì' else 'no' end as passo_1,
  case when exists (select 1 from pg_proc p
                     where p.oid = to_regprocedure('public.chiudi_elevazioni_sessione()')
                       and has_function_privilege('authenticated', p.oid, 'execute')
                       and not has_function_privilege('anon', p.oid, 'execute'))
       then 'sì' else 'no' end as passi_2_e_3;


-- ------------------------------------------------------------
-- PASSO 1 — la funzione: chiude le elevazioni aperte di questo login su
-- questo dispositivo, e dice quante. Senza login, o senza il dato della
-- sessione, non chiude niente e risponde 0.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.chiudi_elevazioni_sessione()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_login uuid := auth.uid();
  v_sessione text := public.sessione_login();
  v_chiuse integer := 0;
begin
  if v_login is null or v_sessione is null then
    return 0;
  end if;

  update public.pin_gettoni g
    set chiuso_il = now()
    where g.postazione_id = v_login
      and g.sessione = v_sessione
      and g.tipo = 'elevazione'
      and g.chiuso_il is null
      and g.scade_il > now();
  get diagnostics v_chiuse = row_count;

  return v_chiuse;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 2 — tolta a chi non ha il login
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.chiudi_elevazioni_sessione() from public, anon;


-- ------------------------------------------------------------
-- PASSO 3 — data a chi ha il login (chiude solo le proprie)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function public.chiudi_elevazioni_sessione() to authenticated;


-- ------------------------------------------------------------
-- PASSO 4 — l'API rilegge le funzioni
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- PASSO 5 — PROVA con gettoni finti, poi annullata
-- Prende un login che non vede Stipendi e un super admin, scrive 7
-- gettoni finti (nessun PIN vero viene letto o cambiato), ricarica «per
-- finta» nei panni di quel login e controlla 9 casi. Poi rifiuta tutto
-- con un errore voluto: NIENTE resta salvato.
--
-- DEVE SUCCEDERE: un errore rosso che contiene
--   «PROVA_OK — 9 casi su 9; niente e' stato salvato»
-- ⛔ Se il messaggio e' un altro (PROVA_FALLITA, permission denied, o
--   anche «Success»): FERMARSI e mandarlo a Claude.
-- ------------------------------------------------------------
do $$
declare
  v_io text := current_user;
  v_login uuid;
  v_capo uuid;
  v_prima text;
  v_dopo text;
  v_senza integer;
  v_vuota integer;
  v_chiuse integer;
  v_ancora integer;
  v_casi integer := 0;
  r record;
begin
  select up.id into v_login
    from public.user_profiles up
    where up.is_active is not false
      and public.permesso_utente(up.id, 'stipendi') = 'none'
    order by up.id limit 1;
  select up.id into v_capo
    from public.user_profiles up
    where up.is_active is not false and up.role = 'super_admin'
    order by up.id limit 1;
  if v_login is null or v_capo is null then
    raise exception 'PROVA_FALLITA: non trovo un login senza Stipendi o un super admin attivo';
  end if;

  -- il firmatario e' sempre il super admin; cambia tutto il resto
  insert into public.pin_gettoni (id, postazione_id, firmatario_id, scade_il, chiuso_il, tipo, sessione) values
    ('76000000-0000-4000-8000-000000000001', v_login, v_capo, now() + interval '5 minutes', null, 'elevazione', 'prova76-qui'),
    ('76000000-0000-4000-8000-000000000002', v_login, v_capo, now() + interval '5 minutes', null, 'firma',      'prova76-qui'),
    ('76000000-0000-4000-8000-000000000003', v_login, v_capo, now() + interval '5 minutes', null, 'elevazione', 'prova76-altro'),
    ('76000000-0000-4000-8000-000000000004', v_capo,  v_capo, now() + interval '5 minutes', null, 'elevazione', 'prova76-qui'),
    ('76000000-0000-4000-8000-000000000005', v_login, v_capo, now() + interval '5 minutes', null, 'elevazione', null),
    ('76000000-0000-4000-8000-000000000006', v_login, v_capo, now() - interval '1 minute',  null, 'elevazione', 'prova76-qui'),
    ('76000000-0000-4000-8000-000000000007', v_login, v_capo, now() + interval '5 minutes', now() - interval '2 minutes', 'elevazione', 'prova76-qui');

  -- nei panni di chi ha il login
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_login, 'role', 'authenticated')::text, true);
  v_senza := public.chiudi_elevazioni_sessione();
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'session_id', 'prova76-qui')::text, true);
  v_vuota := public.chiudi_elevazioni_sessione();
  perform set_config('request.jwt.claims', json_build_object('sub', v_login, 'role', 'authenticated', 'session_id', 'prova76-qui')::text, true);
  v_prima := public.livello_accesso('stipendi');
  v_chiuse := public.chiudi_elevazioni_sessione();
  v_dopo := public.livello_accesso('stipendi');
  v_ancora := public.chiudi_elevazioni_sessione();
  execute format('set local role %I', v_io);

  -- caso 1: senza il dato della sessione, o senza login, non chiude niente
  if v_senza <> 0 or v_vuota <> 0 then
    raise exception 'PROVA_FALLITA: senza sessione o senza login ha chiuso % e % gettoni', v_senza, v_vuota;
  end if;
  v_casi := v_casi + 1;

  -- caso 2: prima del ricaricamento alzato, dopo no
  if v_prima is distinct from 'write' or v_dopo is distinct from 'none' then
    raise exception 'PROVA_FALLITA: Stipendi prima «%» (atteso write), dopo «%» (atteso none)', v_prima, v_dopo;
  end if;
  v_casi := v_casi + 1;

  -- casi 3-9: i sette gettoni, uno per uno
  for r in
    select t.caso, t.atteso,
           case when g.chiuso_il is null then 'aperto'
                when g.chiuso_il = now() then 'chiuso adesso'
                else 'chiuso prima' end as trovato
    from (values
      ('76000000-0000-4000-8000-000000000001'::uuid, 'elevazione di questo dispositivo', 'chiuso adesso'),
      ('76000000-0000-4000-8000-000000000002'::uuid, 'firma di questo dispositivo',      'aperto'),
      ('76000000-0000-4000-8000-000000000003'::uuid, 'altro dispositivo, stesso login',  'aperto'),
      ('76000000-0000-4000-8000-000000000004'::uuid, 'altro login',                      'aperto'),
      ('76000000-0000-4000-8000-000000000005'::uuid, 'gettone senza sessione',           'aperto'),
      ('76000000-0000-4000-8000-000000000006'::uuid, 'elevazione gia'' scaduta',         'aperto'),
      ('76000000-0000-4000-8000-000000000007'::uuid, 'elevazione gia'' chiusa',          'chiuso prima')
    ) as t(id, caso, atteso)
    left join public.pin_gettoni g on g.id = t.id
    order by t.id
  loop
    if r.trovato is distinct from r.atteso then
      raise exception 'PROVA_FALLITA: caso «%»: atteso %, uscito %', r.caso, r.atteso, r.trovato;
    end if;
    v_casi := v_casi + 1;
  end loop;

  if v_chiuse <> 1 or v_ancora <> 0 then
    raise exception 'PROVA_FALLITA: chiusi % gettoni (atteso 1), poi % (atteso 0)', v_chiuse, v_ancora;
  end if;

  raise exception 'PROVA_OK — % casi su 9; niente e'' stato salvato', v_casi;
end
$$;


-- ------------------------------------------------------------
-- V1 — la funzione e chi puo' chiamarla
-- Salvare come: Migrazione_76_v1.csv
-- DEVE SUCCEDERE: 2 righe
--   chiudi_elevazione           definer sì   con_login sì   senza_login no
--   chiudi_elevazioni_sessione  definer sì   con_login sì   senza_login no
-- ------------------------------------------------------------
select p.proname as funzione,
       case when p.prosecdef then 'sì' else 'no' end as definer,
       case when has_function_privilege('authenticated', p.oid, 'execute') then 'sì' else 'no' end as con_login,
       case when has_function_privilege('anon', p.oid, 'execute') then 'sì' else 'no' end as senza_login
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and p.proname in ('chiudi_elevazione', 'chiudi_elevazioni_sessione')
order by 1;


-- ------------------------------------------------------------
-- V2 — la prova non ha lasciato niente
-- Salvare come: Migrazione_76_v2.csv
-- DEVE SUCCEDERE: 1 riga, gettoni_di_prova_rimasti = 0
-- ------------------------------------------------------------
select count(*) as gettoni_di_prova_rimasti
from public.pin_gettoni g
where g.sessione like 'prova76-%'
   or g.id::text like '76000000-0000-4000-8000-%';
