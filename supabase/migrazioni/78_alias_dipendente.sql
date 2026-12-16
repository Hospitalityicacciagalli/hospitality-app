-- ============================================================
-- MIGRAZIONE 78 — ALIAS DEL DIPENDENTE: I DATI VERI IN UNA TABELLA CHE LEGGE SOLO IL SUPER ADMIN
-- 15 dicembre 2026
--
-- IL PROBLEMA:
--   Un dipendente deve comparire nel programma con un nome diverso da
--   quello anagrafico (l'Alias). Oggi la scheda (staff_members) ha un
--   solo nome e cognome, e chiunque abbia un login la legge tutta, codice
--   fiscale compreso (letture A1-A3 del 15/12). Il codice fiscale rivela
--   genere, data di nascita e consonanti del nome vero.
--
-- DECISIONI di Florestano (14 e 15/12, Appunti_Alias_Dipendente_*):
--   - per una scheda con Alias, in staff_members restano solo l'Alias
--     (nome e cognome mostrati) e i dati di lavoro: reparto, contratto,
--     paga, telefono. Nome e cognome veri, codice fiscale, data e luogo di
--     nascita, indirizzo, citta', email vanno nella tabella nuova
--     staff_dati_riservati, che legge e scrive SOLO il super admin
--     (oggi: solo Florestano, lettura A8);
--   - nessun segno in staff_members: il segno e' l'esistenza della riga
--     riservata, e la vede solo il super admin;
--   - per gli altri la persona NON appare come riservata: un documento
--     col suo codice fiscale resta «non abbinato» come per uno sconosciuto;
--     nessun rifiuto se un altro crea una scheda coi dati veri: la scheda
--     nasce, e solo il super admin riceve l'avviso «incrocia una scheda
--     Alias: fonderle?»;
--   - fusione solo se la scheda nuova e' vuota (esame della migrazione 77):
--     i dati veri passano nella riservata e la scheda nuova si cancella;
--   - l'Alias si puo' mettere anche a una scheda che ha gia' i dati veri
--     (si spostano nella riservata);
--   - l'Alias NON si toglie mai: si cambia solo il testo;
--   - eliminare una scheda con Alias vuota: come le altre; la riga
--     riservata si cancella insieme, senza mai essere nominata;
--   - is_super_admin() guarda anche «attivo».
--
-- COSA FA:
--   1. la tabella staff_dati_riservati (una riga per scheda con Alias),
--      con la regola «solo super admin» e senza la cancellazione a mano;
--   2. is_super_admin() vale solo per un profilo attivo;
--   3. dipendente_esame (77) conosce la tredicesima tabella e non la
--      nomina mai;
--   4. un custode sulle modifiche di staff_members: se qualcuno scrive un
--      dato vero (codice fiscale, nascita, indirizzo, citta', email) in
--      una scheda con Alias, il dato non resta nella scheda: va nella
--      riservata se li' manca, altrimenti si scarta. Senza messaggi;
--   5. dipendenti_da_codice_fiscale(elenco): per buste, cessazione,
--      UniLav. Al super admin risponde anche con le schede Alias; agli
--      altri come se non esistessero;
--   6. dipendente_metti_alias(scheda, nome, cognome): solo super admin;
--   7. dipendente_incroci_alias(): solo super admin (agli altri niente);
--   8. dipendente_fondi_in_alias(nuova, alias): solo super admin, solo
--      se la scheda nuova non ha storia.
--
-- COSA CAMBIA IN SALA E IN RECEPTION: niente finche' non arrivano le
--   pagine. Nessuna scheda ha l'Alias dopo questa migrazione.
--
-- COSA NON FA:
--   - non cambia nessuna pagina (vengono dopo: StaffForm, StaffDetail,
--     StaffList, BustePaga, Cessazione, CampagnaImporta, Giornate);
--   - l'abbinamento per NOME (Campagna) resta nella pagina: il super
--     admin legge anche la tabella riservata, gli altri ricevono zero righe;
--   - non chiude la lettura di staff_members (blocco 1b, piu' avanti);
--   - non funziona con l'elevazione PIN: il super admin e' il login di
--     Florestano, non il suo PIN su una postazione altrui;
--   - nessuna funzione per togliere l'Alias (decisione del 15/12).
--
-- PASSI:
--   0     sola lettura, PUNTO D'ARRESTO
--   S     sola lettura: quali passi sono gia' passati
--   1-6   la tabella staff_dati_riservati, i permessi, la regola
--   7     is_super_admin() guarda «attivo»
--   8     dipendente_esame conosce la tabella nuova
--   9-10  il custode e il suo aggancio a staff_members
--   11-14 le quattro funzioni
--   15-16 chi puo' chiamare le funzioni
--   17    notify pgrst
--   18    PROVA con schede finte, poi annulla tutto.
--         DEVE finire con l'errore «PROVA_OK».
--   V1-V4 verifiche
--
-- COME SI TORNA INDIETRO, se servisse (un'istruzione per volta; la
-- tabella si cancella solo se e' vuota, altrimenti chiedere a Claude):
--   drop trigger if exists staff_members_custodisci_riservati on public.staff_members;
--   drop function if exists public.dipendente_fondi_in_alias(uuid, uuid);
--   drop function if exists public.dipendente_incroci_alias();
--   drop function if exists public.dipendente_metti_alias(uuid, text, text);
--   drop function if exists public.dipendenti_da_codice_fiscale(text[]);
--   drop function if exists public.staff_members_custodisci_riservati();
--   drop table if exists public.staff_dati_riservati;
--   is_super_admin() e dipendente_esame(): rimettere il testo della 77
--   e delle letture A6.
--
-- Tutti i passi sono ripetibili. Si esegue UN PASSO ALLA VOLTA, in ordine.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: quello che la migrazione presuppone
-- Salvare come: Migrazione_78_p0.csv
-- Costo: trascurabile (cataloghi e una tabella di pochi profili)
--
-- DEVE SUCCEDERE: 10 righe, tutte con esito «ok».
-- ⛔ PUNTO D'ARRESTO: se anche una sola riga dice «FERMATI», fermarsi e
--   mandare il CSV a Claude. (Se si ripete il passo 0 a meta', le righe
--   riconoscono gli oggetti di questa migrazione e restano «ok».)
-- ------------------------------------------------------------
select c.n, c.controllo, c.trovato, c.atteso,
       case when c.trovato = c.atteso then 'ok' else 'FERMATI' end as esito
from (
  select 1 as n, 'legami verso staff_members (tranne staff_dati_riservati): quanti / quanti a cascata' as controllo,
         (select count(*) || ' / ' || count(*) filter (where k.confdeltype = 'c')
            from pg_constraint k
           where k.contype = 'f' and k.confrelid = to_regclass('public.staff_members')
             and k.conrelid is distinct from to_regclass('public.staff_dati_riservati')) as trovato,
         '12 / 12' as atteso
  union all
  select 2, 'tabella staff_dati_riservati: assente, o gia'' di questa migrazione',
         case when to_regclass('public.staff_dati_riservati') is null then 'ok'
              when (select count(*) from information_schema.columns c
                     where c.table_schema = 'public' and c.table_name = 'staff_dati_riservati'
                       and c.column_name in ('staff_id', 'first_name', 'last_name', 'fiscal_code',
                                             'birth_date', 'birth_place', 'address', 'city', 'email')) = 9
                then 'ok'
              else 'una tabella diversa con lo stesso nome' end, 'ok'
  union all
  select 3, 'is_super_admin(): esiste, del proprietario (definer)',
         (select count(*) from pg_proc p
           where p.prosecdef and p.oid = to_regprocedure('public.is_super_admin()'))::text, '1'
  union all
  select 4, 'user_profiles.is_active: tipo',
         (select max(c.data_type) from information_schema.columns c
           where c.table_schema = 'public' and c.table_name = 'user_profiles'
             and c.column_name = 'is_active'), 'boolean'
  union all
  select 5, 'super admin / di cui attivi (deve restare almeno Florestano)',
         (select count(*) || ' / ' || count(*) filter (where up.is_active is not false)
            from public.user_profiles up where up.role = 'super_admin'), '1 / 1'
  union all
  select 6, 'dipendente_esame della migrazione 77, del proprietario',
         (select count(*) from pg_proc p
           where p.prosecdef and p.oid = to_regprocedure('public.dipendente_esame(uuid)')
             and p.prosrc like '%livello_accesso%')::text, '1'
  union all
  select 7, 'colonne di staff_members usate dalla migrazione',
         (select count(*) from information_schema.columns c
           where c.table_schema = 'public' and c.table_name = 'staff_members'
             and c.column_name in ('id', 'first_name', 'last_name', 'fiscal_code', 'birth_date',
               'birth_place', 'address', 'city', 'email', 'phone', 'department_id',
               'department_value', 'job_title', 'job_title_value', 'contract_type', 'hire_date',
               'contract_end_date', 'contract_end_date_prevista', 'weekly_hours'))::text, '19'
  union all
  select 8, 'funzione update_updated_at() (orario di modifica)',
         (select count(*) from pg_proc p
           where p.oid = to_regprocedure('public.update_updated_at()'))::text, '1'
  union all
  select 9, 'funzioni con gli stessi nomi che NON sono di questa migrazione',
         (select count(*) from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname in ('staff_members_custodisci_riservati', 'dipendenti_da_codice_fiscale',
                               'dipendente_metti_alias', 'dipendente_incroci_alias',
                               'dipendente_fondi_in_alias')
             and p.prosrc not like '%staff_dati_riservati%')::text, '0'
  union all
  select 10, 'altri controlli sulle modifiche di staff_members (oltre all''orario)',
         (select count(*) from pg_trigger g
           where g.tgrelid = to_regclass('public.staff_members')
             and not g.tgisinternal
             and (g.tgtype & 16) <> 0
             and g.tgname not in ('staff_members_updated_at', 'staff_members_custodisci_riservati'))::text, '0'
) c
order by c.n;


-- ------------------------------------------------------------
-- STATO — sola lettura: quali passi sono gia' passati
-- Non e' obbligatoria: serve se ci si interrompe a meta'.
-- Prima del passo 1: tutti «no». Dopo il passo 16: tutti «sì».
-- ------------------------------------------------------------
select
  case when to_regclass('public.staff_dati_riservati') is not null then 'sì' else 'no' end as passo_1,
  case when exists (select 1 from pg_class t where t.oid = to_regclass('public.staff_dati_riservati') and t.relrowsecurity)
       then 'sì' else 'no' end as passo_2,
  case when to_regclass('public.staff_dati_riservati') is not null
        and not has_table_privilege('anon', 'public.staff_dati_riservati', 'select')
        and not has_table_privilege('authenticated', 'public.staff_dati_riservati', 'delete')
        and has_table_privilege('authenticated', 'public.staff_dati_riservati', 'update')
       then 'sì' else 'no' end as passi_3_4_5,
  case when exists (select 1 from pg_policies p where p.schemaname = 'public'
                     and p.tablename = 'staff_dati_riservati' and p.policyname = 'Solo il super admin')
       then 'sì' else 'no' end as passo_6,
  case when exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.staff_dati_riservati')
                     and g.tgname = 'staff_dati_riservati_updated_at')
       then 'sì' else 'no' end as passo_6b,
  case when (select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.is_super_admin()')) like '%is_active%'
       then 'sì' else 'no' end as passo_7,
  case when (select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.dipendente_esame(uuid)')) like '%staff_dati_riservati%'
       then 'sì' else 'no' end as passo_8,
  case when exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.staff_members')
                     and g.tgname = 'staff_members_custodisci_riservati')
       then 'sì' else 'no' end as passi_9_10,
  case when to_regprocedure('public.dipendenti_da_codice_fiscale(text[])') is not null
        and to_regprocedure('public.dipendente_metti_alias(uuid,text,text)') is not null
        and to_regprocedure('public.dipendente_incroci_alias()') is not null
        and to_regprocedure('public.dipendente_fondi_in_alias(uuid,uuid)') is not null
       then 'sì' else 'no' end as passi_11_14,
  case when to_regprocedure('public.dipendente_fondi_in_alias(uuid,uuid)') is not null
        and has_function_privilege('authenticated', 'public.dipendente_fondi_in_alias(uuid,uuid)', 'execute')
        and not has_function_privilege('anon', 'public.dipendente_fondi_in_alias(uuid,uuid)', 'execute')
       then 'sì' else 'no' end as passi_15_16;


-- ------------------------------------------------------------
-- PASSO 1 — la tabella dei dati veri
-- Una riga per ogni scheda con Alias. Si cancella insieme alla scheda.
-- Nome e cognome possono mancare (scheda creata col solo Alias, decisione
-- del 14/12: i dati veri si aggiungono dopo).
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create table if not exists public.staff_dati_riservati (
  staff_id    uuid primary key references public.staff_members(id) on delete cascade,
  first_name  text,
  last_name   text,
  fiscal_code text,
  birth_date  date,
  birth_place text,
  address     text,
  city        text,
  email       text,
  created_at  timestamp with time zone not null default now(),
  updated_at  timestamp with time zone not null default now()
);


-- ------------------------------------------------------------
-- PASSO 2 — la tabella obbedisce alle regole (RLS)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter table public.staff_dati_riservati enable row level security;


-- ------------------------------------------------------------
-- PASSO 3 — chiusa a chi non ha il login
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke all on table public.staff_dati_riservati from public, anon;


-- ------------------------------------------------------------
-- PASSO 4 — nessuno la cancella a mano: le righe se ne vanno solo
-- insieme alla scheda (l'Alias non si toglie, decisione del 15/12)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke delete, truncate, references, trigger on table public.staff_dati_riservati from authenticated;


-- ------------------------------------------------------------
-- PASSO 5 — chi ha il login puo' leggere, aggiungere, modificare:
-- ma la regola del passo 6 lo lascia fare solo al super admin
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant select, insert, update on table public.staff_dati_riservati to authenticated;


-- ------------------------------------------------------------
-- PASSO 6 — la regola: solo il super admin. Per tutti gli altri la
-- tabella e' vuota e non si scrive.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_policies p
                  where p.schemaname = 'public' and p.tablename = 'staff_dati_riservati'
                    and p.policyname = 'Solo il super admin') then
    create policy "Solo il super admin" on public.staff_dati_riservati
      for all to authenticated
      using (public.is_super_admin())
      with check (public.is_super_admin());
  end if;
end
$$;


-- ------------------------------------------------------------
-- PASSO 6b — l'orario di modifica, come nelle altre tabelle
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace trigger staff_dati_riservati_updated_at
  before update on public.staff_dati_riservati
  for each row execute function public.update_updated_at();


-- ------------------------------------------------------------
-- PASSO 7 — is_super_admin() guarda anche «attivo»
-- Tocca solo: le regole di permission_profiles e user_profiles, le
-- funzioni admin_list_user_emails e reset_pin (letture A7), e la regola
-- nuova del passo 6. Florestano e' attivo (A8): per lui non cambia niente.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.is_super_admin()
returns boolean
language sql
security definer
set search_path to 'public'
as $function$
  select exists (
    select 1 from user_profiles
    where id = auth.uid() and role = 'super_admin' and is_active is not false
  );
$function$;


-- ------------------------------------------------------------
-- PASSO 8 — dipendente_esame (migrazione 77) conosce la tredicesima
-- tabella. Le righe riservate si cancellano insieme alla scheda e NON
-- vengono mai nominate (decisione del 15/12): ne' conteggio ne' nome.
-- E' il testo della 77 con una sola differenza: 'staff_dati_riservati'
-- nell'elenco delle tabelle conosciute.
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
  -- bloccano (regola 58). staff_dati_riservati e' conosciuta (migrazione
  -- 78): si cancella insieme alla scheda e non si nomina mai.
  for r in
    select k.conrelid::regclass::text as tabella, a.attname::text as colonna
    from pg_constraint k
    join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1]
    where k.contype = 'f'
      and k.confrelid = 'public.staff_members'::regclass
      and k.conrelid::regclass::text <> all (array[
        'staff_shifts', 'staff_leaves', 'staff_availability', 'staff_member_departments',
        'stip_movimenti', 'stip_ferie_movimenti', 'stip_ore_campagna', 'stip_mesi',
        'stip_profili', 'stip_stipendi_storico', 'stip_tariffe_storico', 'stip_giornate_target',
        'staff_dati_riservati'])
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
-- PASSO 9 — il custode: un dato vero scritto in una scheda con Alias
-- non resta nella scheda. Se nella riservata quel dato manca, ci va;
-- se c'e' gia', vince quello della riservata e il nuovo si scarta.
-- Nessun messaggio (un messaggio rivelerebbe l'Alias). Nome e cognome
-- della scheda sono l'Alias: chi li cambia cambia l'Alias.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.staff_members_custodisci_riservati()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $fn$
begin
  if not exists (select 1 from public.staff_dati_riservati r where r.staff_id = new.id) then
    return new;
  end if;

  if new.fiscal_code is not null or new.birth_date is not null or new.birth_place is not null
     or new.address is not null or new.city is not null or new.email is not null then
    update public.staff_dati_riservati r
       set fiscal_code = coalesce(r.fiscal_code, nullif(btrim(new.fiscal_code), '')),
           birth_date  = coalesce(r.birth_date,  new.birth_date),
           birth_place = coalesce(r.birth_place, nullif(btrim(new.birth_place), '')),
           address     = coalesce(r.address,     nullif(btrim(new.address), '')),
           city        = coalesce(r.city,        nullif(btrim(new.city), '')),
           email       = coalesce(r.email,       nullif(btrim(new.email), ''))
     where r.staff_id = new.id;
    new.fiscal_code := null;
    new.birth_date  := null;
    new.birth_place := null;
    new.address     := null;
    new.city        := null;
    new.email       := null;
  end if;

  return new;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 10 — il custode agganciato alle modifiche delle schede
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace trigger staff_members_custodisci_riservati
  before update on public.staff_members
  for each row execute function public.staff_members_custodisci_riservati();


-- ------------------------------------------------------------
-- PASSO 11 — dipendenti_da_codice_fiscale: quale scheda ha questi
-- codici fiscali (buste paga, cessazione, UniLav).
-- Lavora coi permessi di chi la chiama: al super admin risponde anche
-- con le schede Alias (alias = true); agli altri la tabella riservata e'
-- vuota, quindi quelle persone sono «non abbinate» come uno sconosciuto.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.dipendenti_da_codice_fiscale(p_codici text[])
returns table (codice_fiscale text, staff_id uuid, alias boolean)
language sql
stable
security invoker
set search_path to 'public'
as $fn$
  -- staff_dati_riservati: il super admin vede anche queste righe
  with cercati as (
    select distinct upper(btrim(c)) as cf
    from unnest(p_codici) c
    where nullif(btrim(c), '') is not null
  )
  select k.cf, m.id, false
    from cercati k
    join public.staff_members m on upper(btrim(m.fiscal_code)) = k.cf
  union all
  select k.cf, r.staff_id, true
    from cercati k
    join public.staff_dati_riservati r on upper(btrim(r.fiscal_code)) = k.cf
  order by 1, 3 desc;
$fn$;


-- ------------------------------------------------------------
-- PASSO 12 — dipendente_metti_alias(scheda, nome, cognome): solo il
-- super admin. Se la scheda non ha ancora l'Alias: i dati veri passano
-- nella riservata, la scheda prende l'Alias. Se l'ha gia': cambia solo
-- il testo dell'Alias.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.dipendente_metti_alias(p_staff_id uuid, p_nome text, p_cognome text)
returns void
language plpgsql
security invoker
set search_path to 'public'
as $fn$
begin
  -- staff_dati_riservati: solo il super admin
  if not public.is_super_admin() then
    raise exception 'Non permesso: solo il super admin.' using errcode = 'P0001';
  end if;
  if nullif(btrim(p_nome), '') is null or nullif(btrim(p_cognome), '') is null then
    raise exception 'Scrivi nome e cognome dell''Alias.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.staff_members m where m.id = p_staff_id) then
    raise exception 'Scheda del dipendente non trovata.' using errcode = 'P0001';
  end if;

  if not exists (select 1 from public.staff_dati_riservati r where r.staff_id = p_staff_id) then
    insert into public.staff_dati_riservati
      (staff_id, first_name, last_name, fiscal_code, birth_date, birth_place, address, city, email)
    select m.id, nullif(btrim(m.first_name), ''), nullif(btrim(m.last_name), ''),
           nullif(btrim(m.fiscal_code), ''), m.birth_date, nullif(btrim(m.birth_place), ''),
           nullif(btrim(m.address), ''), nullif(btrim(m.city), ''), nullif(btrim(m.email), '')
      from public.staff_members m
     where m.id = p_staff_id;
  end if;

  update public.staff_members m
     set first_name = btrim(p_nome),
         last_name = btrim(p_cognome),
         fiscal_code = null, birth_date = null, birth_place = null,
         address = null, city = null, email = null
   where m.id = p_staff_id;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 13 — dipendente_incroci_alias(): le schede normali che
-- incrociano una scheda Alias per codice fiscale o per nome e cognome
-- veri (in qualunque ordine). Solo il super admin riceve righe; agli
-- altri risponde vuoto, senza errore.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.dipendente_incroci_alias()
returns table (scheda uuid, scheda_nome text, alias uuid, alias_nome text, motivo text)
language sql
stable
security invoker
set search_path to 'public'
as $fn$
  -- staff_dati_riservati: solo il super admin vede le righe
  with norm as (
    select r.staff_id,
           upper(btrim(r.fiscal_code)) as cf,
           lower(regexp_replace(btrim(coalesce(r.first_name, '') || ' ' || coalesce(r.last_name, '')), '\s+', ' ', 'g')) as nc,
           lower(regexp_replace(btrim(coalesce(r.last_name, '') || ' ' || coalesce(r.first_name, '')), '\s+', ' ', 'g')) as cn,
           nullif(btrim(r.first_name), '') is not null and nullif(btrim(r.last_name), '') is not null as nome_completo
      from public.staff_dati_riservati r
  ),
  coppie as (
    select m.id as scheda,
           btrim(coalesce(m.first_name, '') || ' ' || coalesce(m.last_name, '')) as scheda_nome,
           n.staff_id as alias,
           (nullif(btrim(m.fiscal_code), '') is not null and upper(btrim(m.fiscal_code)) = n.cf) as per_cf,
           (n.nome_completo
            and lower(regexp_replace(btrim(coalesce(m.first_name, '') || ' ' || coalesce(m.last_name, '')), '\s+', ' ', 'g'))
                in (n.nc, n.cn)) as per_nome
      from public.staff_members m
      cross join norm n
     where public.is_super_admin()
       and m.id <> n.staff_id
       and not exists (select 1 from public.staff_dati_riservati x where x.staff_id = m.id)
  )
  select c.scheda, c.scheda_nome, c.alias,
         btrim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')),
         case when c.per_cf and c.per_nome then 'codice fiscale e nome'
              when c.per_cf then 'codice fiscale'
              else 'nome e cognome' end
    from coppie c
    join public.staff_members a on a.id = c.alias
   where c.per_cf or c.per_nome
   order by 2, 4;
$fn$;


-- ------------------------------------------------------------
-- PASSO 14 — dipendente_fondi_in_alias(nuova, alias): solo il super
-- admin, solo se la scheda nuova non ha storia (esame della 77).
-- I dati veri della nuova vanno nella riservata dove mancano; i dati di
-- lavoro (telefono, reparto, mansione, contratto, date) vanno nella
-- scheda Alias dove mancano. Dove le due schede hanno valori diversi
-- vince la scheda Alias, e la risposta lo dice. Poi la nuova si cancella.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.dipendente_fondi_in_alias(p_nuova uuid, p_alias uuid)
returns text
language plpgsql
security invoker
set search_path to 'public'
as $fn$
declare
  n public.staff_members%rowtype;
  a public.staff_members%rowtype;
  r public.staff_dati_riservati%rowtype;
  v_storia text;
  v_diversi text[] := array[]::text[];
  v_presi text[] := array[]::text[];
begin
  -- staff_dati_riservati: solo il super admin
  if not public.is_super_admin() then
    raise exception 'Non permesso: solo il super admin.' using errcode = 'P0001';
  end if;
  if p_nuova = p_alias then
    raise exception 'Le due schede sono la stessa.' using errcode = 'P0001';
  end if;
  select * into n from public.staff_members m where m.id = p_nuova;
  if not found then
    raise exception 'Scheda nuova non trovata.' using errcode = 'P0001';
  end if;
  select * into a from public.staff_members m where m.id = p_alias;
  select * into r from public.staff_dati_riservati x where x.staff_id = p_alias;
  if a.id is null or r.staff_id is null then
    raise exception 'La seconda scheda non ha un Alias.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.staff_dati_riservati x where x.staff_id = p_nuova) then
    raise exception 'Anche la scheda nuova ha un Alias: unirle a mano.' using errcode = 'P0001';
  end if;

  select string_agg(e.testo, '; ' order by e.posto) into v_storia
    from public.dipendente_esame(p_nuova) e
   where e.genere = 'storia';
  if v_storia is not null then
    raise exception 'Non unite: la scheda nuova ha una storia (%). L''avviso resta: si uniscono più avanti.', v_storia
      using errcode = 'P0001';
  end if;

  -- che cosa si prende e che cosa e' diverso (per la risposta)
  if r.first_name is null and nullif(btrim(n.first_name), '') is not null then v_presi := array_append(v_presi, 'nome vero'); end if;
  if r.last_name is null and nullif(btrim(n.last_name), '') is not null then v_presi := array_append(v_presi, 'cognome vero'); end if;
  if r.fiscal_code is null and nullif(btrim(n.fiscal_code), '') is not null then v_presi := array_append(v_presi, 'codice fiscale'); end if;
  if r.birth_date is null and n.birth_date is not null then v_presi := array_append(v_presi, 'data di nascita'); end if;
  if r.birth_place is null and nullif(btrim(n.birth_place), '') is not null then v_presi := array_append(v_presi, 'luogo di nascita'); end if;
  if r.address is null and nullif(btrim(n.address), '') is not null then v_presi := array_append(v_presi, 'indirizzo'); end if;
  if r.city is null and nullif(btrim(n.city), '') is not null then v_presi := array_append(v_presi, 'città'); end if;
  if r.email is null and nullif(btrim(n.email), '') is not null then v_presi := array_append(v_presi, 'email'); end if;

  if lower(btrim(r.first_name)) <> lower(btrim(n.first_name)) then v_diversi := array_append(v_diversi, 'nome vero'); end if;
  if lower(btrim(r.last_name)) <> lower(btrim(n.last_name)) then v_diversi := array_append(v_diversi, 'cognome vero'); end if;
  if upper(btrim(r.fiscal_code)) <> upper(btrim(n.fiscal_code)) then v_diversi := array_append(v_diversi, 'codice fiscale'); end if;
  if r.birth_date <> n.birth_date then v_diversi := array_append(v_diversi, 'data di nascita'); end if;
  if lower(btrim(r.birth_place)) <> lower(btrim(n.birth_place)) then v_diversi := array_append(v_diversi, 'luogo di nascita'); end if;
  if lower(btrim(r.address)) <> lower(btrim(n.address)) then v_diversi := array_append(v_diversi, 'indirizzo'); end if;
  if lower(btrim(r.city)) <> lower(btrim(n.city)) then v_diversi := array_append(v_diversi, 'città'); end if;
  if lower(btrim(r.email)) <> lower(btrim(n.email)) then v_diversi := array_append(v_diversi, 'email'); end if;

  if a.phone is null and nullif(btrim(n.phone), '') is not null then v_presi := array_append(v_presi, 'telefono'); end if;
  if a.department_id is null and n.department_id is not null then v_presi := array_append(v_presi, 'reparto'); end if;
  if a.job_title is null and nullif(btrim(n.job_title), '') is not null then v_presi := array_append(v_presi, 'mansione'); end if;
  if a.hire_date is null and n.hire_date is not null then v_presi := array_append(v_presi, 'data di assunzione'); end if;
  if a.contract_end_date is null and n.contract_end_date is not null then v_presi := array_append(v_presi, 'fine contratto'); end if;
  if a.hire_date <> n.hire_date then v_diversi := array_append(v_diversi, 'data di assunzione'); end if;
  if a.contract_end_date <> n.contract_end_date then v_diversi := array_append(v_diversi, 'fine contratto'); end if;

  update public.staff_dati_riservati x
     set first_name  = coalesce(x.first_name,  nullif(btrim(n.first_name), '')),
         last_name   = coalesce(x.last_name,   nullif(btrim(n.last_name), '')),
         fiscal_code = coalesce(x.fiscal_code, nullif(btrim(n.fiscal_code), '')),
         birth_date  = coalesce(x.birth_date,  n.birth_date),
         birth_place = coalesce(x.birth_place, nullif(btrim(n.birth_place), '')),
         address     = coalesce(x.address,     nullif(btrim(n.address), '')),
         city        = coalesce(x.city,        nullif(btrim(n.city), '')),
         email       = coalesce(x.email,       nullif(btrim(n.email), ''))
   where x.staff_id = p_alias;

  update public.staff_members m
     set phone                      = coalesce(m.phone,                      n.phone),
         department_id              = coalesce(m.department_id,              n.department_id),
         department_value           = coalesce(m.department_value,           n.department_value),
         job_title                  = coalesce(m.job_title,                  n.job_title),
         job_title_value            = coalesce(m.job_title_value,            n.job_title_value),
         hire_date                  = coalesce(m.hire_date,                  n.hire_date),
         contract_end_date          = coalesce(m.contract_end_date,          n.contract_end_date),
         contract_end_date_prevista = coalesce(m.contract_end_date_prevista, n.contract_end_date_prevista)
   where m.id = p_alias;

  delete from public.staff_members m where m.id = p_nuova;

  return 'Unite. Presi dalla scheda nuova: '
         || coalesce(nullif(array_to_string(v_presi, ', '), ''), 'niente')
         || '. Diversi, tenuti quelli della scheda Alias: '
         || coalesce(nullif(array_to_string(v_diversi, ', '), ''), 'niente') || '.';
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 15 — tolte a chi non ha il login (e il custode a tutti: lo
-- chiama solo il database)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function
  public.dipendenti_da_codice_fiscale(text[]),
  public.dipendente_metti_alias(uuid, text, text),
  public.dipendente_incroci_alias(),
  public.dipendente_fondi_in_alias(uuid, uuid),
  public.staff_members_custodisci_riservati()
from public, anon;


-- ------------------------------------------------------------
-- PASSO 16 — date a chi ha il login (dentro controllano da sole il
-- super admin); il custode resta chiuso anche a loro
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function
  public.dipendenti_da_codice_fiscale(text[]),
  public.dipendente_metti_alias(uuid, text, text),
  public.dipendente_incroci_alias(),
  public.dipendente_fondi_in_alias(uuid, uuid)
to authenticated;


-- ------------------------------------------------------------
-- PASSO 16b — il custode non lo chiama nessuno a mano
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.staff_members_custodisci_riservati() from authenticated;


-- ------------------------------------------------------------
-- PASSO 17 — l'API rilegge tabelle e funzioni
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- PASSO 18 — PROVA con schede finte, poi annullata
-- Prende due login veri: uno con Staff in modifica e senza Stipendi,
-- e il super admin. Crea 4 schede finte («PROVA78»), prova tutto nei
-- loro panni e controlla 20 casi. Poi rifiuta tutto con un errore
-- voluto: NIENTE resta salvato (nemmeno il caso 20, che spegne per un
-- istante il super admin).
--
-- DEVE SUCCEDERE: un errore rosso che contiene
--   «PROVA_OK — 20 casi su 20; niente e' stato salvato»
-- ⛔ Se il messaggio e' un altro (PROVA_FALLITA, violates ..., permission
--   denied, o anche «Success»): FERMARSI e mandarlo a Claude.
-- ------------------------------------------------------------
do $$
declare
  v_io text := current_user;
  v_staff uuid;
  v_capo uuid;
  v_a uuid := '78000000-0000-4000-8000-00000000000a';  -- avra' l'Alias
  v_b uuid := '78000000-0000-4000-8000-00000000000b';  -- doppione vuoto
  v_c uuid := '78000000-0000-4000-8000-00000000000c';  -- doppione con storia
  v_d uuid := '78000000-0000-4000-8000-00000000000d';  -- scheda normale
  v_cf text := 'PRVPRV80A01H501Z';
  v_msg text;
  v_txt text;
  v_n integer;
  v_casi integer := 0;
begin
  select up.id into v_staff
    from public.user_profiles up
    where up.is_active is not false and up.role <> 'super_admin'
      and public.permesso_utente(up.id, 'staff') = 'write'
      and public.permesso_utente(up.id, 'stipendi') = 'none'
    order by up.id limit 1;
  select up.id into v_capo
    from public.user_profiles up
    where up.is_active is not false and up.role = 'super_admin'
    order by up.id limit 1;
  if v_staff is null or v_capo is null then
    raise exception 'PROVA_FALLITA: non trovo i due login (Staff senza Stipendi, super admin)';
  end if;

  insert into public.staff_members (id, first_name, last_name, fiscal_code, birth_date, birth_place, city, email, phone) values
    (v_a, 'PROVA78', 'Vero', v_cf, date '1980-01-01', 'Roma', 'Caserta', 'vero@prova78.it', '333000');
  insert into public.staff_members (id, first_name, last_name, fiscal_code, address, hire_date) values
    (v_b, 'Prova78', 'Vero', lower(v_cf), 'Via Prova 1', date '2026-12-01'),
    (v_c, 'PROVA78', 'storia', v_cf, null, null);
  insert into public.staff_members (id, first_name, last_name) values
    (v_d, 'PROVA78', 'normale');
  insert into public.stip_ferie_movimenti (staff_id, data_inizio, giorni) values (v_c, date '2026-02-02', 1);

  -- caso 1: chi ha Staff non puo' mettere l'Alias
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  begin
    set local role authenticated;
    perform public.dipendente_metti_alias(v_a, 'Pippo', 'PROVA78');
    v_msg := 'messo';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like 'Non permesso%' then
    raise exception 'PROVA_FALLITA: caso 1 (Alias da chi ha Staff): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 2: chi ha Staff non scrive nella tabella riservata
  begin
    set local role authenticated;
    insert into public.staff_dati_riservati (staff_id, first_name) values (v_d, 'x');
    v_msg := 'scritto';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like '%row-level security%' then
    raise exception 'PROVA_FALLITA: caso 2 (scrittura riservata da chi ha Staff): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 3: il super admin mette l'Alias: i dati veri passano nella riservata
  perform set_config('request.jwt.claims', json_build_object('sub', v_capo, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.dipendente_metti_alias(v_a, ' Pippo ', 'PROVA78');
  execute format('set local role %I', v_io);
  if not exists (select 1 from public.staff_members m where m.id = v_a and m.first_name = 'Pippo'
                   and m.last_name = 'PROVA78' and m.fiscal_code is null and m.birth_date is null
                   and m.birth_place is null and m.city is null and m.email is null and m.phone = '333000')
     or not exists (select 1 from public.staff_dati_riservati r where r.staff_id = v_a
                   and r.first_name = 'PROVA78' and r.last_name = 'Vero' and r.fiscal_code = v_cf
                   and r.birth_date = date '1980-01-01' and r.city = 'Caserta' and r.email = 'vero@prova78.it') then
    raise exception 'PROVA_FALLITA: caso 3 (mettere l''Alias)';
  end if;
  v_casi := v_casi + 1;

  -- caso 4: il super admin legge la riga riservata
  set local role authenticated;
  select count(*) into v_n from public.staff_dati_riservati r where r.staff_id = v_a;
  execute format('set local role %I', v_io);
  if v_n <> 1 then
    raise exception 'PROVA_FALLITA: caso 4 (il super admin legge): % righe', v_n;
  end if;
  v_casi := v_casi + 1;

  -- caso 5: chi ha Staff non vede niente nella riservata
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into v_n from public.staff_dati_riservati;
  execute format('set local role %I', v_io);
  if v_n <> 0 then
    raise exception 'PROVA_FALLITA: caso 5 (chi ha Staff legge la riservata): % righe', v_n;
  end if;
  v_casi := v_casi + 1;

  -- caso 6: chi ha Staff cerca il codice fiscale: trova solo le due schede normali
  set local role authenticated;
  select string_agg(case when d.alias then 'alias' else 'normale' end, ',' order by d.alias desc, d.staff_id)
    into v_txt from public.dipendenti_da_codice_fiscale(array[' ' || lower(v_cf) || ' ', '']) d;
  execute format('set local role %I', v_io);
  if v_txt is distinct from 'normale,normale' then
    raise exception 'PROVA_FALLITA: caso 6 (codice fiscale cercato da chi ha Staff): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 7: chi ha Staff scrive un codice fiscale diverso e un indirizzo
  -- nella scheda Alias: nella scheda non resta niente; l'indirizzo (che
  -- mancava) va nella riservata, il codice fiscale (gia' presente) si scarta
  set local role authenticated;
  update public.staff_members set fiscal_code = 'ALTROCF', address = 'Via Nuova 2', phone = '333111' where id = v_a;
  execute format('set local role %I', v_io);
  if not exists (select 1 from public.staff_members m where m.id = v_a and m.fiscal_code is null
                   and m.address is null and m.phone = '333111')
     or not exists (select 1 from public.staff_dati_riservati r where r.staff_id = v_a
                   and r.fiscal_code = v_cf and r.address = 'Via Nuova 2') then
    raise exception 'PROVA_FALLITA: caso 7 (il custode)';
  end if;
  v_casi := v_casi + 1;

  -- caso 8: chi ha Staff chiede gli incroci: niente, senza errore
  set local role authenticated;
  select count(*) into v_n from public.dipendente_incroci_alias();
  execute format('set local role %I', v_io);
  if v_n <> 0 then
    raise exception 'PROVA_FALLITA: caso 8 (incroci per chi ha Staff): % righe', v_n;
  end if;
  v_casi := v_casi + 1;

  -- caso 9: chi ha Staff non puo' unire
  begin
    set local role authenticated;
    perform public.dipendente_fondi_in_alias(v_b, v_a);
    v_msg := 'unite';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like 'Non permesso%' then
    raise exception 'PROVA_FALLITA: caso 9 (unire da chi ha Staff): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 10: il super admin cerca il codice fiscale: anche la scheda Alias
  perform set_config('request.jwt.claims', json_build_object('sub', v_capo, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select string_agg(case when d.alias then 'alias' else 'normale' end, ',' order by d.alias desc, d.staff_id)
    into v_txt from public.dipendenti_da_codice_fiscale(array[v_cf]) d;
  execute format('set local role %I', v_io);
  if v_txt is distinct from 'alias,normale,normale' then
    raise exception 'PROVA_FALLITA: caso 10 (codice fiscale cercato dal super admin): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 11: il super admin vede gli incroci: B per codice fiscale e nome, C per codice fiscale
  set local role authenticated;
  select string_agg(i.scheda_nome || ' = ' || i.motivo, ' | ' order by i.scheda_nome)
    into v_txt from public.dipendente_incroci_alias() i where i.alias = v_a;
  execute format('set local role %I', v_io);
  if v_txt is distinct from 'PROVA78 storia = codice fiscale | Prova78 Vero = codice fiscale e nome' then
    raise exception 'PROVA_FALLITA: caso 11 (incroci per il super admin): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 12: la scheda con storia non si unisce, e resta
  begin
    set local role authenticated;
    perform public.dipendente_fondi_in_alias(v_c, v_a);
    v_msg := 'unite';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like 'Non unite: la scheda nuova ha una storia (1 registrazione di ferie godute)%'
     or not exists (select 1 from public.staff_members where id = v_c) then
    raise exception 'PROVA_FALLITA: caso 12 (unire una scheda con storia): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 13: due schede senza Alias non si uniscono
  begin
    set local role authenticated;
    perform public.dipendente_fondi_in_alias(v_b, v_d);
    v_msg := 'unite';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like 'La seconda scheda non ha un Alias%' then
    raise exception 'PROVA_FALLITA: caso 13 (seconda scheda senza Alias): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 14: il doppione vuoto si unisce: la data di assunzione passa alla
  -- scheda Alias, la scheda nuova sparisce, la risposta dice cosa
  set local role authenticated;
  select public.dipendente_fondi_in_alias(v_b, v_a) into v_txt;
  execute format('set local role %I', v_io);
  if v_txt is distinct from 'Unite. Presi dalla scheda nuova: data di assunzione. Diversi, tenuti quelli della scheda Alias: indirizzo.'
     or exists (select 1 from public.staff_members where id = v_b)
     or not exists (select 1 from public.staff_members m where m.id = v_a and m.hire_date = date '2026-12-01'
                      and m.address is null and m.fiscal_code is null)
     or not exists (select 1 from public.staff_dati_riservati r where r.staff_id = v_a and r.address = 'Via Nuova 2') then
    raise exception 'PROVA_FALLITA: caso 14 (unire il doppione vuoto): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 15: il super admin cambia il testo dell'Alias; i dati veri restano
  set local role authenticated;
  perform public.dipendente_metti_alias(v_a, 'Pluto', 'PROVA78');
  execute format('set local role %I', v_io);
  if not exists (select 1 from public.staff_members m where m.id = v_a and m.first_name = 'Pluto')
     or not exists (select 1 from public.staff_dati_riservati r where r.staff_id = v_a
                      and r.first_name = 'PROVA78' and r.fiscal_code = v_cf) then
    raise exception 'PROVA_FALLITA: caso 15 (cambiare il testo dell''Alias)';
  end if;
  v_casi := v_casi + 1;

  -- caso 16: nessuno cancella a mano la riga riservata (l'Alias non si toglie)
  begin
    set local role authenticated;
    delete from public.staff_dati_riservati where staff_id = v_a;
    v_msg := 'cancellata';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like '%permission denied%' or not exists (select 1 from public.staff_dati_riservati where staff_id = v_a) then
    raise exception 'PROVA_FALLITA: caso 16 (cancellare la riga riservata): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 17: chi ha Staff esamina la scheda Alias: la riservata non compare
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select string_agg(e.genere || ': ' || e.testo, ' | ' order by e.posto) into v_txt from public.dipendente_esame(v_a) e;
  execute format('set local role %I', v_io);
  if v_txt is not null then
    raise exception 'PROVA_FALLITA: caso 17 (esame della scheda Alias): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 18: chi ha Staff elimina la scheda Alias vuota: se ne va anche la riservata
  begin
    set local role authenticated;
    delete from public.staff_members where id = v_a;
    v_msg := 'eliminata';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg <> 'eliminata'
     or exists (select 1 from public.staff_members where id = v_a)
     or exists (select 1 from public.staff_dati_riservati where staff_id = v_a) then
    raise exception 'PROVA_FALLITA: caso 18 (eliminare la scheda Alias vuota): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 19: una scheda senza Alias si modifica come sempre (il custode non tocca)
  set local role authenticated;
  update public.staff_members set fiscal_code = 'CFNORMALE', email = 'n@prova78.it' where id = v_d;
  execute format('set local role %I', v_io);
  if not exists (select 1 from public.staff_members m where m.id = v_d
                   and m.fiscal_code = 'CFNORMALE' and m.email = 'n@prova78.it') then
    raise exception 'PROVA_FALLITA: caso 19 (scheda normale)';
  end if;
  v_casi := v_casi + 1;

  -- caso 20: un super admin non attivo non e' piu' super admin
  insert into public.staff_dati_riservati (staff_id, first_name) values (v_d, 'PROVA78');
  update public.user_profiles set is_active = false where id = v_capo;
  perform set_config('request.jwt.claims', json_build_object('sub', v_capo, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into v_n from public.staff_dati_riservati;
  execute format('set local role %I', v_io);
  update public.user_profiles set is_active = true where id = v_capo;
  if v_n <> 0 then
    raise exception 'PROVA_FALLITA: caso 20 (super admin non attivo legge ancora): % righe', v_n;
  end if;
  v_casi := v_casi + 1;

  raise exception 'PROVA_OK — % casi su 20; niente e'' stato salvato', v_casi;
end
$$;


-- ------------------------------------------------------------
-- V1 — la tabella: regole, permessi, righe
-- Salvare come: Migrazione_78_v1.csv
-- DEVE SUCCEDERE: 1 riga
--   rls sì | regole 1 | senza_login niente | con_login INSERT,SELECT,UPDATE | righe 0
-- ------------------------------------------------------------
select case when t.relrowsecurity then 'sì' else 'no' end as rls,
       (select count(*) from pg_policies p where p.schemaname = 'public' and p.tablename = 'staff_dati_riservati') as regole,
       coalesce((select string_agg(g.privilege_type, ',' order by g.privilege_type)
                   from information_schema.role_table_grants g
                  where g.table_schema = 'public' and g.table_name = 'staff_dati_riservati'
                    and g.grantee = 'anon'), 'niente') as senza_login,
       (select string_agg(g.privilege_type, ',' order by g.privilege_type)
          from information_schema.role_table_grants g
         where g.table_schema = 'public' and g.table_name = 'staff_dati_riservati'
           and g.grantee = 'authenticated') as con_login,
       (select count(*) from public.staff_dati_riservati) as righe
from pg_class t
where t.oid = to_regclass('public.staff_dati_riservati');


-- ------------------------------------------------------------
-- V2 — le funzioni e chi puo' chiamarle
-- Salvare come: Migrazione_78_v2.csv
-- DEVE SUCCEDERE: 7 righe
--   dipendente_esame                     definer sì  con_login sì  senza_login no
--   dipendente_fondi_in_alias            definer no  con_login sì  senza_login no
--   dipendente_incroci_alias             definer no  con_login sì  senza_login no
--   dipendente_metti_alias               definer no  con_login sì  senza_login no
--   dipendenti_da_codice_fiscale         definer no  con_login sì  senza_login no
--   is_super_admin                       definer sì  con_login sì  (senza_login: come prima)
--   staff_members_custodisci_riservati   definer sì  con_login no  senza_login no
-- ------------------------------------------------------------
select p.proname::text as funzione,
       case when p.prosecdef then 'sì' else 'no' end as definer,
       case when has_function_privilege('authenticated', p.oid, 'execute') then 'sì' else 'no' end as con_login,
       case when has_function_privilege('anon', p.oid, 'execute') then 'sì' else 'no' end as senza_login,
       case when p.prosrc like '%is_active%' or p.prosrc like '%staff_dati_riservati%' then 'sì' else 'no' end as di_questa_migrazione
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and p.proname in ('dipendente_esame', 'dipendente_fondi_in_alias', 'dipendente_incroci_alias',
                    'dipendente_metti_alias', 'dipendenti_da_codice_fiscale', 'is_super_admin',
                    'staff_members_custodisci_riservati')
order by 1;


-- ------------------------------------------------------------
-- V3 — i controlli sulla tabella delle schede, e la prova non ha
-- lasciato niente
-- Salvare come: Migrazione_78_v3.csv
-- DEVE SUCCEDERE: 1 riga
--   controlli: staff_members_controlla_eliminazione, staff_members_custodisci_riservati,
--              staff_members_updated_at
--   schede_di_prova_rimaste 0 | super_admin_attivi 1
-- ------------------------------------------------------------
select (select string_agg(g.tgname, ', ' order by g.tgname) from pg_trigger g
         where g.tgrelid = to_regclass('public.staff_members') and not g.tgisinternal) as controlli,
       (select count(*) from public.staff_members m
         where m.first_name in ('PROVA78', 'Prova78', 'Pippo', 'Pluto') and m.last_name in ('PROVA78', 'Vero', 'storia', 'normale')
            or m.id::text like '78000000-0000-4000-8000-%') as schede_di_prova_rimaste,
       (select count(*) from public.user_profiles up
         where up.role = 'super_admin' and up.is_active is not false) as super_admin_attivi;


-- ------------------------------------------------------------
-- V4 — l'esame su tutte le schede vere (sola lettura), come il V3
-- della 77
-- Salvare come: Migrazione_78_v4.csv
-- Costo: piccolo (una decina di conteggi per scheda, sugli indici)
-- DEVE SUCCEDERE: 1 riga, nessun errore. schede = 59 (lettura A9);
--   con_storia + eliminabili = schede. Il 12/12 (Migrazione_77_v3.csv)
--   erano 58 / 51 / 7: una scheda nuova da allora, quindi 52/7 o 51/8.
--   Se i numeri sono altri, mandare il CSV a Claude: nessun dato e' stato toccato.
-- ------------------------------------------------------------
select count(*) as schede,
       count(*) filter (where exists (select 1 from public.dipendente_esame(m.id) e where e.genere = 'storia')) as con_storia,
       count(*) filter (where not exists (select 1 from public.dipendente_esame(m.id) e where e.genere = 'storia')) as eliminabili
from public.staff_members m;
