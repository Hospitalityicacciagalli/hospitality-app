-- ============================================================
-- MIGRAZIONE 77 — L'ELIMINAZIONE DI UN DIPENDENTE LA CONTROLLA IL DATABASE
-- 12 dicembre 2026
--
-- IL PROBLEMA:
--   Oggi e' la pagina (ArchivioDipendente.jsx) a contare turni, assenze,
--   pagamenti e mesi di stipendio prima di eliminare una scheda. Il
--   database non controlla niente, e le 12 tabelle collegate alla scheda
--   si cancellano tutte insieme a lei (letture P1 del 10/12). Quando la
--   lettura degli stipendi sara' chiusa, chi ha Staff ma non Stipendi
--   vedrebbe «zero pagamenti» e i pagamenti sparirebbero davvero.
--
-- DECISIONI di Florestano (10/12 e 12/12):
--   - il database rifiuta l'eliminazione se la scheda ha una storia, e lo
--     dice senza importi;
--   - chi non ha Stipendi legge solo «pagamenti registrati», «mesi di
--     stipendio con dati»: niente numeri ne' mesi. Chi ha Stipendi legge
--     anche quanti e quali mesi;
--   - una scheda con impostazioni paghe (profilo, stipendio mensile,
--     tariffa, obiettivo di giornate) la elimina solo chi ha Stipendi in
--     modifica;
--   - una cessazione registrata blocca l'eliminazione;
--   - il blocco vale per tutte le strade, anche il pannello di Supabase;
--   - elimina chi puo' oggi: Staff o Turni in modifica, anche col PIN;
--   - un mese conta come vuoto se ha solo il conteggio automatico di un
--     «resort»; per gli altri quel numero blocca;
--   - una tabella nuova collegata alla scheda, se ha righe, blocca finche'
--     non si decide altro (regola 58).
--
-- COSA FA:
--   1. dipendente_esame(scheda): dice cosa c'e' collegato a una scheda,
--      riga per riga: «storia» (blocca) o «pulizia» (si cancella insieme).
--      La usera' la pagina nuova.
--   2. un controllo sul database (trigger) prima di ogni eliminazione di
--      una scheda: se l'esame trova storia, o manca il permesso, rifiuta
--      con «Non eliminato: …». Codice d'errore P0001, mai 23503: la pagina
--      di oggi, con 23503, proverebbe a cancellare a mano i mesi.
--
-- COSA CAMBIA IN SALA E IN RECEPTION: niente. Chi elimina una scheda con
--   la pagina di oggi riceve gli stessi blocchi di prima, piu' quelli
--   nuovi (cessazione, impostazioni paghe, conteggio a mano), scritti dal
--   database. La pagina nuova arriva dopo questa migrazione.
--
-- COSA NON FA:
--   - non chiude ancora la lettura ne' la scrittura di staff_* e stip_*;
--   - non registra chi ha eliminato (come oggi);
--   - non copre TRUNCATE (nessuno lo usa).
--
-- PASSI:
--   0    sola lettura, PUNTO D'ARRESTO: quello che la migrazione presuppone
--   S    sola lettura: quali passi sono gia' passati (quando serve)
--   1    funzione dipendente_esame
--   2-3  chi puo' chiamarla
--   4    funzione del controllo
--   5    nessuno la chiama a mano
--   6    il controllo agganciato alla tabella staff_members
--   7    notify pgrst
--   8    PROVA con schede finte, poi annulla tutto.
--        DEVE finire con l'errore «PROVA_OK».
--   V1-V3 verifiche
--
-- COME SI TORNA INDIETRO, se servisse (un'istruzione per volta):
--   drop trigger if exists staff_members_controlla_eliminazione on public.staff_members;
--   drop function if exists public.staff_members_prima_di_eliminare();
--   drop function if exists public.dipendente_esame(uuid);
--
-- Tutti i passi sono ripetibili. Si esegue UN PASSO ALLA VOLTA, in ordine.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: quello che la migrazione presuppone
-- Salvare come: Migrazione_77_p0.csv
-- Costo: trascurabile (solo cataloghi)
--
-- DEVE SUCCEDERE: 7 righe, tutte con esito «ok».
-- ⛔ PUNTO D'ARRESTO: se anche una sola riga dice «FERMATI», fermarsi e
--   mandare il CSV a Claude. (Se si ripete il passo 0 DOPO il passo 6,
--   le righe 6 e 7 restano «ok»: riconoscono gli oggetti di questa
--   migrazione.)
-- ------------------------------------------------------------
select c.n, c.controllo, c.trovato, c.atteso,
       case when c.trovato = c.atteso then 'ok' else 'FERMATI' end as esito
from (
  select 1 as n, 'legami verso staff_members: quanti / quanti a cascata' as controllo,
         (select count(*) || ' / ' || count(*) filter (where k.confdeltype = 'c')
            from pg_constraint k
           where k.contype = 'f' and k.confrelid = to_regclass('public.staff_members')) as trovato,
         '12 / 12' as atteso
  union all
  select 2, 'legami che puntano alle tabelle che si cancellano insieme alla scheda',
         (select count(*) from pg_constraint k
           where k.contype = 'f'
             and k.confrelid in (select to_regclass('public.' || t) from unnest(array[
               'staff_availability', 'staff_member_departments', 'stip_mesi', 'stip_profili',
               'stip_stipendi_storico', 'stip_tariffe_storico', 'stip_giornate_target']) t))::text, '0'
  union all
  select 3, 'legami per cui cancellare un''altra cosa cancella la scheda',
         (select count(*) from pg_constraint k
           where k.contype = 'f' and k.conrelid = to_regclass('public.staff_members')
             and k.confdeltype = 'c')::text, '0'
  union all
  select 4, 'livello_accesso della migrazione 75, del proprietario (definer)',
         (select count(*) from pg_proc p
           where p.prosecdef and p.oid = to_regprocedure('public.livello_accesso(text)'))::text, '1'
  union all
  select 5, 'colonne usate dalla migrazione',
         (select count(*) from information_schema.columns c
           where c.table_schema = 'public'
             and (c.table_name, c.column_name) in (
               ('staff_members', 'id'), ('staff_members', 'data_cessazione'),
               ('stip_mesi', 'staff_id'), ('stip_mesi', 'anno'), ('stip_mesi', 'mese'),
               ('stip_mesi', 'conteggio_euro'), ('stip_profili', 'staff_id'), ('stip_profili', 'tipo'),
               ('stip_ferie_movimenti', 'giorni'), ('stip_giornate_target', 'target')))::text, '10'
  union all
  select 6, 'funzioni con gli stessi nomi che NON sono di questa migrazione',
         (select count(*) from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and ((p.proname = 'dipendente_esame' and p.prosrc not like '%livello_accesso%')
               or (p.proname = 'staff_members_prima_di_eliminare' and p.prosrc not like '%dipendente_esame%')))::text, '0'
  union all
  select 7, 'altri controlli sulle eliminazioni di staff_members',
         (select count(*) from pg_trigger g
           where g.tgrelid = to_regclass('public.staff_members')
             and not g.tgisinternal
             and (g.tgtype & 8) <> 0
             and g.tgname <> 'staff_members_controlla_eliminazione')::text, '0'
) c
order by c.n;


-- ------------------------------------------------------------
-- STATO — sola lettura: quali passi sono gia' passati
-- Non e' obbligatoria: serve se ci si interrompe a meta'.
-- Prima del passo 1: quattro «no». Dopo il passo 6: quattro «sì».
-- ------------------------------------------------------------
select
  case when to_regprocedure('public.dipendente_esame(uuid)') is not null then 'sì' else 'no' end as passo_1,
  case when to_regprocedure('public.dipendente_esame(uuid)') is not null
        and has_function_privilege('authenticated', 'public.dipendente_esame(uuid)', 'execute')
        and not has_function_privilege('anon', 'public.dipendente_esame(uuid)', 'execute')
       then 'sì' else 'no' end as passi_2_e_3,
  case when to_regprocedure('public.staff_members_prima_di_eliminare()') is not null
        and not has_function_privilege('authenticated', 'public.staff_members_prima_di_eliminare()', 'execute')
       then 'sì' else 'no' end as passi_4_e_5,
  case when exists (select 1 from pg_trigger g
                     where g.tgrelid = to_regclass('public.staff_members')
                       and g.tgname = 'staff_members_controlla_eliminazione')
       then 'sì' else 'no' end as passo_6;


-- ------------------------------------------------------------
-- PASSO 1 — dipendente_esame: cosa c'e' collegato a una scheda.
-- Una riga per ogni cosa trovata: posto (l'ordine), genere («storia»
-- blocca, «pulizia» si cancella insieme alla scheda), testo da mostrare.
-- Mai importi. Chi non ha Staff ne' Turni in modifica riceve
-- «Non eliminato: manca il permesso o il PIN è scaduto.»
-- Dal SQL Editor (nessun login) risponde come a chi ha tutti i permessi.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.dipendente_esame(p_staff_id uuid)
returns table (posto integer, genere text, testo text)
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_claims text := nullif(current_setting('request.jwt.claims', true), '');
  v_sistema boolean;
  v_vede boolean;
  v_scrive boolean;
  v_cessazione date;
  v_n integer;
  v_vuoti integer;
  v_mesi text;
  v_profili integer;
  v_stipendi integer;
  v_tariffe integer;
  v_obiettivi integer;
  r record;
begin
  -- «sistema» = nessun login: SQL Editor, pannello, chiave di servizio
  v_sistema := auth.uid() is null
    and coalesce(v_claims::jsonb ->> 'role', '') not in ('anon', 'authenticated');

  if not v_sistema
     and coalesce(public.livello_accesso('staff'), 'none') <> 'write'
     and coalesce(public.livello_accesso('turni'), 'none') <> 'write' then
    raise exception 'Non eliminato: manca il permesso o il PIN è scaduto.' using errcode = 'P0001';
  end if;

  select m.data_cessazione into v_cessazione
    from public.staff_members m where m.id = p_staff_id;
  if not found then
    raise exception 'Scheda del dipendente non trovata.' using errcode = 'P0001';
  end if;

  v_vede := v_sistema or coalesce(public.livello_accesso('stipendi'), 'none') in ('read', 'write');
  v_scrive := v_sistema or coalesce(public.livello_accesso('stipendi'), 'none') = 'write';

  -- ── STORIA: blocca ───────────────────────────────────────
  select count(*) into v_n from public.staff_shifts s where s.staff_id = p_staff_id;
  if v_n > 0 then
    posto := 1; genere := 'storia';
    testo := v_n || case when v_n = 1 then ' turno' else ' turni' end;
    return next;
  end if;

  select count(*) into v_n from public.staff_leaves s where s.staff_id = p_staff_id;
  if v_n > 0 then
    posto := 2; genere := 'storia';
    testo := v_n || case when v_n = 1 then ' assenza o richiesta di ferie' else ' assenze o richieste di ferie' end;
    return next;
  end if;

  if v_cessazione is not null then
    posto := 3; genere := 'storia';
    testo := 'cessazione registrata (' || to_char(v_cessazione, 'DD/MM/YYYY') || ')';
    return next;
  end if;

  select count(*) into v_n from public.stip_movimenti s where s.staff_id = p_staff_id;
  if v_n > 0 then
    posto := 4; genere := 'storia';
    testo := case when not v_vede then 'pagamenti registrati'
                  when v_n = 1 then '1 pagamento (bonifico, contanti o anticipo)'
                  else v_n || ' pagamenti (bonifici, contanti o anticipi)' end;
    return next;
  end if;

  select count(*) into v_n from public.stip_ferie_movimenti s where s.staff_id = p_staff_id;
  if v_n > 0 then
    posto := 5; genere := 'storia';
    testo := case when not v_vede then 'ferie godute registrate'
                  when v_n = 1 then '1 registrazione di ferie godute'
                  else v_n || ' registrazioni di ferie godute' end;
    return next;
  end if;

  select count(*) into v_n from public.stip_ore_campagna s where s.staff_id = p_staff_id;
  if v_n > 0 then
    posto := 6; genere := 'storia';
    testo := case when not v_vede then 'ore di campagna registrate'
                  when v_n = 1 then '1 giornata di ore in campagna'
                  else v_n || ' giornate di ore in campagna' end;
    return next;
  end if;

  -- mesi di stipendio: «con dati» se una persona ha scritto qualcosa.
  -- Ogni colonna conta (anche quelle che nasceranno), tranne le chiavi,
  -- le date di sistema e il conteggio; il conteggio conta solo se la
  -- persona non ha un profilo «resort» (per i resort lo scrive la pagina).
  select count(*) filter (where d.con_dati),
         count(*) filter (where not d.con_dati),
         string_agg(case when d.con_dati then
                      (array['gennaio','febbraio','marzo','aprile','maggio','giugno','luglio',
                             'agosto','settembre','ottobre','novembre','dicembre'])[d.mese] || ' ' || d.anno
                    end, ', ' order by d.anno, d.mese)
    into v_n, v_vuoti, v_mesi
    from (
      select m.anno, m.mese,
             exists (
               select 1
               from jsonb_each(to_jsonb(m) - array['id', 'staff_id', 'anno', 'mese',
                                                   'created_at', 'updated_at', 'conteggio_euro']) e
               where not (jsonb_typeof(e.value) = 'null'
                          or e.value = 'false'::jsonb
                          or (jsonb_typeof(e.value) = 'string' and btrim(e.value #>> '{}') = '')
                          or (jsonb_typeof(e.value) = 'number' and (e.value #>> '{}')::numeric = 0))
             )
             or (coalesce(m.conteggio_euro, 0) <> 0
                 and not exists (select 1 from public.stip_profili p
                                  where p.staff_id = m.staff_id and p.tipo = 'resort')) as con_dati
      from public.stip_mesi m
      where m.staff_id = p_staff_id
    ) d;
  if v_n > 0 then
    posto := 7; genere := 'storia';
    testo := case when not v_vede then 'mesi di stipendio con dati'
                  else 'dati di stipendio in ' || v_mesi || ' (busta, ore, extra, TFR, riporto, conteggio o note)' end;
    return next;
  end if;

  -- impostazioni paghe: si cancellano insieme solo per chi ha Stipendi
  -- in modifica; per gli altri bloccano
  select count(*) into v_profili   from public.stip_profili s          where s.staff_id = p_staff_id;
  select count(*) into v_stipendi  from public.stip_stipendi_storico s where s.staff_id = p_staff_id;
  select count(*) into v_tariffe   from public.stip_tariffe_storico s  where s.staff_id = p_staff_id;
  select count(*) into v_obiettivi from public.stip_giornate_target s  where s.staff_id = p_staff_id;
  if v_profili + v_stipendi + v_tariffe + v_obiettivi > 0 and not v_scrive then
    posto := 8; genere := 'storia';
    testo := 'impostazioni paghe: può eliminarla solo chi gestisce gli stipendi';
    return next;
  end if;

  -- tabelle collegate che questa funzione non conosce: se hanno righe,
  -- bloccano (regola 58)
  for r in
    select k.conrelid::regclass::text as tabella, a.attname::text as colonna
    from pg_constraint k
    join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1]
    where k.contype = 'f'
      and k.confrelid = 'public.staff_members'::regclass
      and k.conrelid::regclass::text <> all (array[
        'staff_shifts', 'staff_leaves', 'staff_availability', 'staff_member_departments',
        'stip_movimenti', 'stip_ferie_movimenti', 'stip_ore_campagna', 'stip_mesi',
        'stip_profili', 'stip_stipendi_storico', 'stip_tariffe_storico', 'stip_giornate_target'])
    order by 1, 2
  loop
    execute format('select count(*) from %s where %I = $1', r.tabella, r.colonna)
      into v_n using p_staff_id;
    if v_n > 0 then
      posto := 9; genere := 'storia';
      testo := v_n || case when v_n = 1 then ' riga' else ' righe' end || ' in ' || r.tabella
        || ' (tabella non ancora prevista: chiedere a chi segue il programma)';
      return next;
    end if;
  end loop;

  -- ── PULIZIA: si cancella insieme alla scheda ─────────────
  if v_scrive then
    if v_profili > 0 then
      posto := 11; genere := 'pulizia';
      testo := v_profili || case when v_profili = 1 then ' profilo paghe' else ' profili paghe' end;
      return next;
    end if;
    if v_stipendi > 0 then
      posto := 12; genere := 'pulizia';
      testo := v_stipendi || case when v_stipendi = 1 then ' riga di stipendio mensile' else ' righe di stipendio mensile' end;
      return next;
    end if;
    if v_tariffe > 0 then
      posto := 13; genere := 'pulizia';
      testo := v_tariffe || case when v_tariffe = 1 then ' tariffa oraria' else ' tariffe orarie' end;
      return next;
    end if;
    if v_obiettivi > 0 then
      posto := 14; genere := 'pulizia';
      testo := v_obiettivi || case when v_obiettivi = 1 then ' obiettivo di giornate annue' else ' obiettivi di giornate annue' end;
      return next;
    end if;
  end if;

  select count(*) into v_n from public.staff_availability s where s.staff_id = p_staff_id;
  if v_n > 0 then
    posto := 15; genere := 'pulizia';
    testo := v_n || case when v_n = 1 then ' disponibilità settimanale' else ' disponibilità settimanali' end;
    return next;
  end if;

  select count(*) into v_n from public.staff_member_departments s where s.staff_id = p_staff_id;
  if v_n > 0 then
    posto := 16; genere := 'pulizia';
    testo := v_n || case when v_n = 1 then ' reparto aggiuntivo' else ' reparti aggiuntivi' end;
    return next;
  end if;

  if v_vuoti > 0 then
    posto := 17; genere := 'pulizia';
    testo := case when v_vuoti = 1 then '1 mese di stipendio senza dati, creato in automatico'
                  else v_vuoti || ' mesi di stipendio senza dati, creati in automatico' end;
    return next;
  end if;

  return;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 2 — dipendente_esame: tolta a chi non ha il login
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.dipendente_esame(uuid) from public, anon;


-- ------------------------------------------------------------
-- PASSO 3 — dipendente_esame: data a chi ha il login (dentro controlla
-- da sola Staff o Turni)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function public.dipendente_esame(uuid) to authenticated;


-- ------------------------------------------------------------
-- PASSO 4 — il controllo prima di ogni eliminazione di una scheda:
-- rifiuta se manca il permesso o se l'esame trova storia.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.staff_members_prima_di_eliminare()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_storia text;
begin
  select string_agg(e.testo, '; ' order by e.posto) into v_storia
    from public.dipendente_esame(old.id) e
    where e.genere = 'storia';

  if v_storia is not null then
    raise exception 'Non eliminato: la scheda ha una storia (%). Se non deve più comparire, archiviala.', v_storia
      using errcode = 'P0001';
  end if;

  return old;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 5 — nessuno la chiama a mano: la chiama solo il database
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.staff_members_prima_di_eliminare() from public, anon, authenticated;


-- ------------------------------------------------------------
-- PASSO 6 — il controllo agganciato alla tabella delle schede
-- Da qui in poi una scheda con storia non si elimina piu', da nessuna
-- strada.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace trigger staff_members_controlla_eliminazione
  before delete on public.staff_members
  for each row execute function public.staff_members_prima_di_eliminare();


-- ------------------------------------------------------------
-- PASSO 7 — l'API rilegge le funzioni
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- PASSO 8 — PROVA con schede finte, poi annullata
-- Prende tre login veri: uno con Staff in modifica e senza Stipendi,
-- uno senza Staff ne' Turni, un super admin. Crea 7 schede finte
-- («PROVA77»), prova a eliminarle nei loro panni e controlla 14 casi.
-- Poi rifiuta tutto con un errore voluto: NIENTE resta salvato.
--
-- DEVE SUCCEDERE: un errore rosso che contiene
--   «PROVA_OK — 14 casi su 14; niente e' stato salvato»
-- ⛔ Se il messaggio e' un altro (PROVA_FALLITA, violates check
--   constraint, permission denied, o anche «Success»): FERMARSI e
--   mandarlo a Claude.
-- ------------------------------------------------------------
do $$
declare
  v_io text := current_user;
  v_staff uuid;
  v_nessuno uuid;
  v_capo uuid;
  v_a uuid := '77000000-0000-4000-8000-00000000000a';
  v_b uuid := '77000000-0000-4000-8000-00000000000b';
  v_c uuid := '77000000-0000-4000-8000-00000000000c';
  v_d uuid := '77000000-0000-4000-8000-00000000000d';
  v_e uuid := '77000000-0000-4000-8000-00000000000e';
  v_f uuid := '77000000-0000-4000-8000-00000000000f';
  v_g uuid := '77000000-0000-4000-8000-000000000010';
  v_msg text;
  v_code text;
  v_txt text;
  v_pat text;
  v_casi integer := 0;
begin
  select up.id into v_staff
    from public.user_profiles up
    where up.is_active is not false and up.role <> 'super_admin'
      and public.permesso_utente(up.id, 'staff') = 'write'
      and public.permesso_utente(up.id, 'stipendi') = 'none'
    order by up.id limit 1;
  select up.id into v_nessuno
    from public.user_profiles up
    where up.is_active is not false and up.role <> 'super_admin'
      and public.permesso_utente(up.id, 'staff') = 'none'
      and public.permesso_utente(up.id, 'turni') = 'none'
    order by up.id limit 1;
  select up.id into v_capo
    from public.user_profiles up
    where up.is_active is not false and up.role = 'super_admin'
    order by up.id limit 1;
  if v_staff is null or v_nessuno is null or v_capo is null then
    raise exception 'PROVA_FALLITA: non trovo i tre login (Staff senza Stipendi, senza Staff ne'' Turni, super admin)';
  end if;

  insert into public.staff_members (id, first_name, last_name, data_cessazione) values
    (v_a, 'PROVA77', 'vuota', null),
    (v_b, 'PROVA77', 'mese con note', null),
    (v_c, 'PROVA77', 'impostazioni paghe', null),
    (v_d, 'PROVA77', 'cessata', date '2026-01-31'),
    (v_e, 'PROVA77', 'ferie godute', null),
    (v_f, 'PROVA77', 'conteggio a mano', null),
    (v_g, 'PROVA77', 'resort automatico', null);
  insert into public.staff_availability (staff_id, day_of_week) values (v_a, 1);
  insert into public.stip_mesi (staff_id, anno, mese) values (v_a, 2026, 1);
  insert into public.stip_mesi (staff_id, anno, mese, note) values (v_b, 2026, 3, 'prova');
  insert into public.stip_giornate_target (staff_id, anno, target) values (v_c, 2026, 100);
  insert into public.stip_ferie_movimenti (staff_id, data_inizio, giorni) values (v_e, date '2026-02-02', 1);
  insert into public.stip_profili (staff_id, tipo) values (v_f, 'campagna');
  insert into public.stip_mesi (staff_id, anno, mese, conteggio_euro) values (v_f, 2026, 2, 1000);
  insert into public.stip_profili (staff_id, tipo) values (v_g, 'resort');
  insert into public.stip_mesi (staff_id, anno, mese, conteggio_euro) values (v_g, 2026, 2, 1000);

  -- caso 1: senza Staff ne' Turni non si elimina
  perform set_config('request.jwt.claims', json_build_object('sub', v_nessuno, 'role', 'authenticated')::text, true);
  begin
    set local role authenticated;
    delete from public.staff_members where id = v_a;
    v_msg := 'eliminata';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like 'Non eliminato: manca il permesso%' or not exists (select 1 from public.staff_members where id = v_a) then
    raise exception 'PROVA_FALLITA: caso 1 (senza permesso): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 2: senza Staff ne' Turni neanche l'esame
  begin
    set local role authenticated;
    perform * from public.dipendente_esame(v_a);
    v_msg := 'esame dato';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like 'Non eliminato: manca il permesso%' then
    raise exception 'PROVA_FALLITA: caso 2 (esame senza permesso): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 3: chi ha Staff vede la scheda vuota: niente storia, due cose da pulire
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select string_agg(e.genere || ': ' || e.testo, ' | ' order by e.posto) into v_txt from public.dipendente_esame(v_a) e;
  execute format('set local role %I', v_io);
  if v_txt is distinct from 'pulizia: 1 disponibilità settimanale | pulizia: 1 mese di stipendio senza dati, creato in automatico' then
    raise exception 'PROVA_FALLITA: caso 3 (esame scheda vuota): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 4: mese con note, chi non ha Stipendi: bloccato, senza il nome del mese
  begin
    set local role authenticated;
    delete from public.staff_members where id = v_b;
    v_msg := 'eliminata'; v_code := '';
  exception when others then v_msg := sqlerrm; v_code := sqlstate;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like 'Non eliminato: la scheda ha una storia (mesi di stipendio con dati)%'
     or v_msg like '%marzo%'
     or not exists (select 1 from public.stip_mesi where staff_id = v_b) then
    raise exception 'PROVA_FALLITA: caso 4 (mese con note): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 5: il rifiuto ha il codice P0001, non 23503
  if v_code is distinct from 'P0001' then
    raise exception 'PROVA_FALLITA: caso 5: codice d''errore «%», atteso P0001', v_code;
  end if;
  v_casi := v_casi + 1;

  -- casi 6-8: impostazioni paghe, cessazione, ferie godute
  for v_txt in select unnest(array[v_c::text, v_d::text, v_e::text]) loop
    begin
      set local role authenticated;
      delete from public.staff_members where id = v_txt::uuid;
      v_msg := 'eliminata';
    exception when others then v_msg := sqlerrm;
    end;
    execute format('set local role %I', v_io);
    v_pat := case v_txt::uuid
               when v_c then '%(impostazioni paghe: può eliminarla solo chi gestisce gli stipendi)%'
               when v_d then '%(cessazione registrata (31/01/2026))%'
               else '%(ferie godute registrate)%' end;
    if v_msg not like v_pat then
      raise exception 'PROVA_FALLITA: caso scheda %: «%»', v_txt, v_msg;
    end if;
    v_casi := v_casi + 1;
  end loop;

  -- caso 9: conteggio in un profilo «campagna»: bloccato anche al super admin
  perform set_config('request.jwt.claims', json_build_object('sub', v_capo, 'role', 'authenticated')::text, true);
  begin
    set local role authenticated;
    delete from public.staff_members where id = v_f;
    v_msg := 'eliminata';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like '%(dati di stipendio in febbraio 2026 (%' then
    raise exception 'PROVA_FALLITA: caso 9 (conteggio campagna): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);

  -- caso 10: la scheda vuota si elimina, e con lei disponibilita' e mese vuoto
  begin
    set local role authenticated;
    delete from public.staff_members where id = v_a;
    v_msg := 'eliminata';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg <> 'eliminata'
     or exists (select 1 from public.staff_members where id = v_a)
     or exists (select 1 from public.staff_availability where staff_id = v_a)
     or exists (select 1 from public.stip_mesi where staff_id = v_a) then
    raise exception 'PROVA_FALLITA: caso 10 (scheda vuota): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 11: il super admin vede il mese
  perform set_config('request.jwt.claims', json_build_object('sub', v_capo, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select string_agg(e.testo, ' | ') into v_txt from public.dipendente_esame(v_b) e where e.genere = 'storia';
  execute format('set local role %I', v_io);
  if v_txt is distinct from 'dati di stipendio in marzo 2026 (busta, ore, extra, TFR, riporto, conteggio o note)' then
    raise exception 'PROVA_FALLITA: caso 11 (dettaglio per chi ha Stipendi): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 12: il super admin elimina la scheda con impostazioni paghe
  begin
    set local role authenticated;
    delete from public.staff_members where id = v_c;
    v_msg := 'eliminata';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg <> 'eliminata' or exists (select 1 from public.stip_giornate_target where staff_id = v_c) then
    raise exception 'PROVA_FALLITA: caso 12 (impostazioni paghe, super admin): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 13: senza login (SQL Editor) il resort con il solo conteggio automatico si elimina
  perform set_config('request.jwt.claims', '', true);
  begin
    delete from public.staff_members where id = v_g;
    v_msg := 'eliminata';
  exception when others then v_msg := sqlerrm;
  end;
  if v_msg <> 'eliminata' or exists (select 1 from public.stip_profili where staff_id = v_g) then
    raise exception 'PROVA_FALLITA: caso 13 (resort, SQL Editor): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 14: senza login la storia blocca lo stesso, col numero
  begin
    delete from public.staff_members where id = v_e;
    v_msg := 'eliminata';
  exception when others then v_msg := sqlerrm;
  end;
  if v_msg not like '%(1 registrazione di ferie godute)%' then
    raise exception 'PROVA_FALLITA: caso 14 (storia, SQL Editor): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  raise exception 'PROVA_OK — % casi su 14; niente e'' stato salvato', v_casi;
end
$$;


-- ------------------------------------------------------------
-- V1 — le funzioni, chi puo' chiamarle, il controllo agganciato
-- Salvare come: Migrazione_77_v1.csv
-- DEVE SUCCEDERE: 3 righe
--   dipendente_esame                  definer sì   con_login sì   senza_login no
--   staff_members_prima_di_eliminare  definer sì   con_login no   senza_login no
--   trigger staff_members_controlla_eliminazione   attivo sì
-- ------------------------------------------------------------
select p.proname::text as oggetto,
       case when p.prosecdef then 'sì' else 'no' end as definer,
       case when has_function_privilege('authenticated', p.oid, 'execute') then 'sì' else 'no' end as con_login,
       case when has_function_privilege('anon', p.oid, 'execute') then 'sì' else 'no' end as senza_login
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and p.proname in ('dipendente_esame', 'staff_members_prima_di_eliminare')
union all
select 'trigger ' || g.tgname, null, null,
       case when g.tgenabled = 'O' then 'attivo sì' else 'attivo NO' end
from pg_trigger g
where g.tgrelid = to_regclass('public.staff_members')
  and g.tgname = 'staff_members_controlla_eliminazione'
order by 1;


-- ------------------------------------------------------------
-- V2 — la prova non ha lasciato niente
-- Salvare come: Migrazione_77_v2.csv
-- DEVE SUCCEDERE: 1 riga, schede_di_prova_rimaste = 0
-- ------------------------------------------------------------
select count(*) as schede_di_prova_rimaste
from public.staff_members m
where m.first_name = 'PROVA77'
   or m.id::text like '77000000-0000-4000-8000-%';


-- ------------------------------------------------------------
-- V3 — l'esame su tutte le schede vere (sola lettura)
-- Salvare come: Migrazione_77_v3.csv
-- Costo: piccolo (una decina di conteggi per scheda, sugli indici)
-- DEVE SUCCEDERE: 1 riga, nessun errore. schede = quante schede ci sono;
--   con_storia la gran parte; eliminabili poche (schede vuote o di
--   prova). Se i numeri sorprendono, mandare il CSV a Claude: nessun
--   dato e' stato toccato.
-- ------------------------------------------------------------
select count(*) as schede,
       count(*) filter (where exists (select 1 from public.dipendente_esame(m.id) e where e.genere = 'storia')) as con_storia,
       count(*) filter (where not exists (select 1 from public.dipendente_esame(m.id) e where e.genere = 'storia')) as eliminabili
from public.staff_members m;
