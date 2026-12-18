-- ============================================================
-- MIGRAZIONE 79 — CONTRATTI DEL DIPENDENTE: LO STORICO DEGLI ACCORDI (RINNOVI ANNUALI)
-- 18 dicembre 2026
--
-- IL PROBLEMA:
--   La scheda (staff_members) tiene UN solo contratto: hire_date,
--   contract_end_date, contract_type, job_title, weekly_hours. I contratti
--   agricoli sono annuali: chi continua riceve ogni anno una UniLav nuova
--   (es. 01/01/2027–31/12/2027). Caricandola, la scheda perderebbe il
--   contratto 2026 e il dipendente sparirebbe dai mesi del 2026.
--
-- DECISIONI di Florestano (18/12, Appunti_Alias_Pagine_2026-12-16.md):
--   - una tabella nuova staff_contratti, UNA RIGA PER UNILAV: scheda,
--     inizio, fine, tipo, qualifica, ore, protocollo, ferie riportate
--     dall'anno prima (di regola 0: le ferie si liquidano a dicembre);
--   - la PAGA non va in questa tabella: resta negli Stipendi;
--   - lo storico lo legge e lo scrive SOLO IL SUPER ADMIN (come
--     staff_dati_riservati, regola «Solo il super admin»);
--   - i soli PERIODI (inizio–fine) li da' a tutti una funzione, cosi' il
--     calcolo «sotto contratto» (Mese, Giornate, Turni, Ferie) funziona
--     anche per chi non e' super admin (le date sono gia' visibili a tutti
--     nella scheda);
--   - due contratti della stessa scheda non si sovrappongono: lo vieta un
--     controllo del database (btree_gist non c'e', lettura R8);
--   - prima riga di contratto solo per le 39 schede con almeno una data
--     (letture R3-R4); la scheda con la fine e senza inizio ha l'inizio
--     vuoto, mostrato come mancante (regola 61); le 20 schede senza date
--     nessuna riga;
--   - la cessazione accorcia la riga del contratto in corso; alla
--     riassunzione la riga vecchia resta com'e';
--   - stip_ferie_situazione (oggi fuori dal repository, lettura G1)
--     somma i giorni di tutti i contratti dell'anno, aggiunge le ferie
--     riportate e toglie le godute;
--   - dipendente_esame conosce la tabella nuova (14 legami) e
--     dipendente_fondi_in_alias ci sposta i contratti.
--
-- COSA FA:
--   1. la tabella staff_contratti con la regola «solo super admin»;
--   2. il divieto di sovrapposizione (controllo su ogni scrittura);
--   3. staff_contratti_periodi(schede): i periodi, per chi ha il login;
--   4. la cessazione (data_cessazione scritta nella scheda) accorcia il
--      contratto che copre quella data; non allunga mai niente;
--   5. la prima riga per le schede con almeno una data, copiata dalla
--      scheda (origine = 'scheda'); protocollo vuoto, ferie riportate 0;
--   6. stip_ferie_situazione riscritta (stesse colonne di oggi): per chi
--      ha righe di contratto conta quelle; per chi non ne ha (gli extra
--      senza date) fa come oggi con le date della scheda;
--   7. dipendente_esame: i contratti si cancellano insieme alla scheda
--      (pulizia, «N contratti (storico)»), non bloccano;
--   8. dipendente_fondi_in_alias: i contratti della scheda nuova passano
--      alla scheda Alias; quelli che si sovrappongono ai suoi si scartano
--      (vince la scheda Alias, come per gli altri dati) e la risposta lo dice.
--
-- COSA CAMBIA IN SALA E IN RECEPTION: niente. Le pagine leggono ancora la
--   scheda. La pagina Ferie del dipendente (StipendioDipendenteDetail)
--   deve dare gli stessi numeri di oggi (verifica V6).
--
-- COSA NON FA:
--   - non cambia nessuna pagina (dopo: StaffForm con la UniLav di rinnovo
--     e «replico le condizioni?», StaffDetail con lo storico, il calcolo
--     unico «sotto contratto», Turni con l'avviso);
--   - NON tiene allineata la scheda con la tabella: una scheda creata o
--     modificata da adesso fino alle pagine nuove non riceve righe da
--     sola. Il passo 14 si puo' rilanciare: aggiunge la prima riga solo
--     alle schede con date e ancora senza righe;
--   - non registra contratti precedenti al programma (regola 61);
--   - la paga resta negli Stipendi.
--
-- PASSI:
--   0      sola lettura, PUNTO D'ARRESTO
--   S      sola lettura: quali passi sono gia' passati
--   1-8    la tabella staff_contratti, i permessi, la regola, l'indice
--   9-10   il divieto di sovrapposizione
--   11     staff_contratti_periodi
--   12-13  la cessazione accorcia il contratto
--   14     la prima riga per le schede con almeno una data
--   15     stip_ferie_situazione riscritta
--   16     dipendente_esame conosce la tabella nuova
--   17     dipendente_fondi_in_alias sposta i contratti
--   18-20  chi puo' chiamare le funzioni
--   21     notify pgrst
--   22     PROVA con schede finte, poi annulla tutto.
--          DEVE finire con l'errore «PROVA_OK».
--   V1-V6  verifiche
--
-- COME SI TORNA INDIETRO, se servisse (un'istruzione per volta; chiedere
-- prima a Claude se nel frattempo sono stati caricati contratti veri):
--   drop trigger if exists staff_members_cessazione_accorcia on public.staff_members;
--   drop function if exists public.staff_members_cessazione_accorcia();
--   drop function if exists public.staff_contratti_periodi(uuid[]);
--   drop table if exists public.staff_contratti;   (porta via anche il suo controllo)
--   drop function if exists public.staff_contratti_no_sovrapposti();
--   stip_ferie_situazione: rimettere il testo della lettura G1 (Rinnovi_G1.csv);
--   dipendente_esame e dipendente_fondi_in_alias: il testo della 78.
--
-- Tutti i passi sono ripetibili. Si esegue UN PASSO ALLA VOLTA, in ordine.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: quello che la migrazione presuppone
-- Salvare come: Migrazione_79_p0.csv
-- Costo: trascurabile (cataloghi e la tabella delle 59 schede)
--
-- DEVE SUCCEDERE: 11 righe, tutte con esito «ok».
-- ⛔ PUNTO D'ARRESTO: se anche una sola riga dice «FERMATI», fermarsi e
--   mandare il CSV a Claude. (Se si ripete il passo 0 a meta', le righe
--   riconoscono gli oggetti di questa migrazione e restano «ok».)
-- ------------------------------------------------------------
select c.n, c.controllo, c.trovato, c.atteso,
       case when c.trovato = c.atteso then 'ok' else 'FERMATI' end as esito
from (
  select 1 as n, 'legami verso staff_members (tranne staff_contratti): quanti / quanti a cascata' as controllo,
         (select count(*) || ' / ' || count(*) filter (where k.confdeltype = 'c')
            from pg_constraint k
           where k.contype = 'f' and k.confrelid = to_regclass('public.staff_members')
             and k.conrelid is distinct from to_regclass('public.staff_contratti')) as trovato,
         '13 / 13' as atteso
  union all
  select 2, 'tabella staff_contratti: assente, o gia'' di questa migrazione',
         case when to_regclass('public.staff_contratti') is null then 'ok'
              when (select count(*) from information_schema.columns c
                     where c.table_schema = 'public' and c.table_name = 'staff_contratti'
                       and c.column_name in ('id', 'staff_id', 'inizio', 'fine', 'tipo', 'qualifica', 'ore',
                                             'protocollo', 'ferie_riportate', 'origine', 'note')) = 11
                then 'ok'
              else 'una tabella diversa con lo stesso nome' end, 'ok'
  union all
  select 3, 'dipendente_esame e dipendente_fondi_in_alias della migrazione 78',
         (select count(*) from pg_proc p
           where p.oid in (to_regprocedure('public.dipendente_esame(uuid)'),
                           to_regprocedure('public.dipendente_fondi_in_alias(uuid,uuid)'))
             and p.prosrc like '%staff_dati_riservati%')::text, '2'
  union all
  select 4, 'is_super_admin() della migrazione 78 (definer, guarda «attivo»)',
         (select count(*) from pg_proc p
           where p.prosecdef and p.oid = to_regprocedure('public.is_super_admin()')
             and p.prosrc like '%is_active%')::text, '1'
  union all
  select 5, 'stip_ferie_situazione(uuid, integer): le colonne di oggi (lettura G1)',
         coalesce((select pg_get_function_result(p.oid) from pg_proc p
                    where p.oid = to_regprocedure('public.stip_ferie_situazione(uuid,integer)')), 'assente'),
         'TABLE(giorni_anno integer, giorni_servizio integer, giorni_ferie_annui numeric, maturato numeric, goduto numeric, residuo numeric)'
  union all
  select 6, 'colonne di staff_members usate dalla migrazione',
         (select count(*) from information_schema.columns c
           where c.table_schema = 'public' and c.table_name = 'staff_members'
             and c.column_name in ('id', 'hire_date', 'contract_end_date', 'contract_type', 'job_title',
                                   'job_title_value', 'weekly_hours', 'data_cessazione', 'first_name',
                                   'last_name'))::text, '10'
  union all
  select 7, 'weekly_hours: tipo (diventa «ore» del contratto)',
         (select max(c.data_type) from information_schema.columns c
           where c.table_schema = 'public' and c.table_name = 'staff_members'
             and c.column_name = 'weekly_hours'), 'integer'
  union all
  select 8, 'schede con almeno una data (riceveranno la prima riga)',
         (select count(*) from public.staff_members m
           where m.hire_date is not null or m.contract_end_date is not null)::text, '39'
  union all
  select 9, 'schede con l''inizio dopo la fine o dopo la cessazione (la riga sarebbe rifiutata)',
         (select count(*) from public.staff_members m
           where m.hire_date > m.contract_end_date or m.hire_date > m.data_cessazione)::text, '0'
  union all
  select 10, 'funzioni con gli stessi nomi che NON sono di questa migrazione',
         (select count(*) from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname in ('staff_contratti_no_sovrapposti', 'staff_contratti_periodi',
                               'staff_members_cessazione_accorcia')
             and p.prosrc not like '%staff_contratti%')::text, '0'
  union all
  select 11, 'funzione update_updated_at() (orario di modifica)',
         (select count(*) from pg_proc p
           where p.oid = to_regprocedure('public.update_updated_at()'))::text, '1'
) c
order by c.n;


-- ------------------------------------------------------------
-- STATO — sola lettura: quali passi sono gia' passati
-- Non e' obbligatoria: serve se ci si interrompe a meta'.
-- Prima del passo 1: tutti «no». Dopo il passo 20: tutti «sì».
-- Il passo 14 non c'e': si rilancia senza danni, le sue righe si
-- contano in V4.
-- ------------------------------------------------------------
select
  case when to_regclass('public.staff_contratti') is not null then 'sì' else 'no' end as passo_1,
  case when exists (select 1 from pg_class t where t.oid = to_regclass('public.staff_contratti') and t.relrowsecurity)
       then 'sì' else 'no' end as passo_2,
  case when to_regclass('public.staff_contratti') is not null
        and not has_table_privilege('anon', 'public.staff_contratti', 'select')
        and not has_table_privilege('authenticated', 'public.staff_contratti', 'truncate')
        and has_table_privilege('authenticated', 'public.staff_contratti', 'delete')
       then 'sì' else 'no' end as passi_3_4_5,
  case when exists (select 1 from pg_policies p where p.schemaname = 'public'
                     and p.tablename = 'staff_contratti' and p.policyname = 'Solo il super admin')
       then 'sì' else 'no' end as passo_6,
  case when exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.staff_contratti')
                     and g.tgname = 'staff_contratti_updated_at')
        and exists (select 1 from pg_indexes i where i.schemaname = 'public'
                     and i.indexname = 'staff_contratti_staff_id_idx')
       then 'sì' else 'no' end as passi_7_8,
  case when exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.staff_contratti')
                     and g.tgname = 'staff_contratti_no_sovrapposti')
       then 'sì' else 'no' end as passi_9_10,
  case when to_regprocedure('public.staff_contratti_periodi(uuid[])') is not null
       then 'sì' else 'no' end as passo_11,
  case when exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.staff_members')
                     and g.tgname = 'staff_members_cessazione_accorcia')
       then 'sì' else 'no' end as passi_12_13,
  case when (select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.stip_ferie_situazione(uuid,integer)')) like '%staff_contratti%'
       then 'sì' else 'no' end as passo_15,
  case when (select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.dipendente_esame(uuid)')) like '%staff_contratti%'
       then 'sì' else 'no' end as passo_16,
  case when (select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.dipendente_fondi_in_alias(uuid,uuid)')) like '%staff_contratti%'
       then 'sì' else 'no' end as passo_17,
  case when to_regprocedure('public.staff_contratti_periodi(uuid[])') is not null
        and has_function_privilege('authenticated', 'public.staff_contratti_periodi(uuid[])', 'execute')
        and not has_function_privilege('anon', 'public.staff_contratti_periodi(uuid[])', 'execute')
        and to_regprocedure('public.staff_members_cessazione_accorcia()') is not null
        and not has_function_privilege('authenticated', 'public.staff_members_cessazione_accorcia()', 'execute')
       then 'sì' else 'no' end as passi_18_20;


-- ------------------------------------------------------------
-- PASSO 1 — la tabella dei contratti: una riga per UniLav
-- L'inizio puo' mancare solo nelle righe ricavate dalla scheda (regola
-- 61: la scheda con la fine e senza inizio). La fine vuota = contratto
-- senza scadenza (indeterminato). Si cancella insieme alla scheda.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create table if not exists public.staff_contratti (
  id              uuid primary key default gen_random_uuid(),
  staff_id        uuid not null references public.staff_members(id) on delete cascade,
  inizio          date,
  fine            date,
  tipo            text,
  qualifica       text,
  ore             integer,
  protocollo      text,
  ferie_riportate numeric not null default 0,
  origine         text not null default 'manuale',
  note            text,
  created_at      timestamp with time zone not null default now(),
  updated_at      timestamp with time zone not null default now(),
  constraint staff_contratti_date_in_ordine check (inizio is null or fine is null or inizio <= fine),
  constraint staff_contratti_inizio_obbligatorio check (inizio is not null or origine = 'scheda'),
  constraint staff_contratti_origine_valida check (origine in ('scheda', 'unilav', 'manuale')),
  constraint staff_contratti_ferie_non_negative check (ferie_riportate >= 0)
);


-- ------------------------------------------------------------
-- PASSO 2 — la tabella obbedisce alle regole (RLS)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter table public.staff_contratti enable row level security;


-- ------------------------------------------------------------
-- PASSO 3 — chiusa a chi non ha il login
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke all on table public.staff_contratti from public, anon;


-- ------------------------------------------------------------
-- PASSO 4 — niente svuotamenti in blocco ne' riferimenti
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke truncate, references, trigger on table public.staff_contratti from authenticated;


-- ------------------------------------------------------------
-- PASSO 5 — chi ha il login puo' leggere, aggiungere, modificare e
-- togliere una riga sbagliata: ma la regola del passo 6 lo lascia fare
-- solo al super admin
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant select, insert, update, delete on table public.staff_contratti to authenticated;


-- ------------------------------------------------------------
-- PASSO 6 — la regola: solo il super admin (la stessa di
-- staff_dati_riservati). Per tutti gli altri la tabella e' vuota.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_policies p
                  where p.schemaname = 'public' and p.tablename = 'staff_contratti'
                    and p.policyname = 'Solo il super admin') then
    create policy "Solo il super admin" on public.staff_contratti
      for all to authenticated
      using (public.is_super_admin())
      with check (public.is_super_admin());
  end if;
end
$$;


-- ------------------------------------------------------------
-- PASSO 7 — l'orario di modifica, come nelle altre tabelle
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace trigger staff_contratti_updated_at
  before update on public.staff_contratti
  for each row execute function public.update_updated_at();


-- ------------------------------------------------------------
-- PASSO 8 — l'indice per scheda (i contratti si cercano sempre per scheda)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create index if not exists staff_contratti_staff_id_idx on public.staff_contratti (staff_id, inizio);


-- ------------------------------------------------------------
-- PASSO 9 — il divieto di sovrapposizione: due contratti della stessa
-- scheda non possono coprire lo stesso giorno. Un inizio vuoto vale
-- «da sempre», una fine vuota «per sempre». Uno attaccato all'altro
-- (31/12 e 01/01) va bene.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.staff_contratti_no_sovrapposti()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_inizio date;
  v_fine date;
begin
  -- fine prima dell'inizio: la rifiuta il vincolo staff_contratti_date_in_ordine
  if new.inizio is not null and new.fine is not null and new.inizio > new.fine then
    return new;
  end if;

  -- staff_contratti: due salvataggi della stessa scheda aspettano uno l'altro
  perform pg_advisory_xact_lock(hashtext('staff_contratti:' || new.staff_id::text));

  select c.inizio, c.fine into v_inizio, v_fine
    from public.staff_contratti c
   where c.staff_id = new.staff_id
     and c.id <> new.id
     and daterange(c.inizio, c.fine, '[]') && daterange(new.inizio, new.fine, '[]')
   order by c.inizio nulls first
   limit 1;

  if found then
    raise exception 'Contratto non salvato: si sovrappone al contratto dal % al % della stessa scheda.',
      coalesce(to_char(v_inizio, 'DD/MM/YYYY'), '(inizio mancante)'),
      coalesce(to_char(v_fine, 'DD/MM/YYYY'), '(senza scadenza)')
      using errcode = 'P0001';
  end if;

  return new;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 10 — il divieto agganciato alla tabella
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace trigger staff_contratti_no_sovrapposti
  before insert or update of staff_id, inizio, fine on public.staff_contratti
  for each row execute function public.staff_contratti_no_sovrapposti();


-- ------------------------------------------------------------
-- PASSO 11 — staff_contratti_periodi(schede): i soli periodi (scheda,
-- inizio, fine), per tutti quelli che hanno il login. Senza elenco: tutte
-- le schede. Niente tipo, qualifica, ore, protocollo, ferie.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.staff_contratti_periodi(p_staff_ids uuid[] default null)
returns table (staff_id uuid, inizio date, fine date)
language sql
stable
security definer
set search_path to 'public'
as $fn$
  -- staff_contratti: solo le date, anche a chi non e' super admin
  select c.staff_id, c.inizio, c.fine
    from public.staff_contratti c
   where p_staff_ids is null or c.staff_id = any (p_staff_ids)
   order by c.staff_id, c.inizio nulls first;
$fn$;


-- ------------------------------------------------------------
-- PASSO 12 — la cessazione accorcia il contratto in corso.
-- Quando nella scheda si scrive (o si cambia) la data di cessazione, il
-- contratto che copre quella data finisce quel giorno. Non allunga mai
-- niente; se nessun contratto copre la data, non tocca niente; i
-- contratti che cominciano dopo restano come sono.
-- Lavora coi permessi del database: chi registra la cessazione (Staff)
-- non vede la tabella dei contratti, ma la riga si accorcia lo stesso.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.staff_members_cessazione_accorcia()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $fn$
begin
  if new.data_cessazione is not null
     and new.data_cessazione is distinct from old.data_cessazione then
    -- staff_contratti: la riga che copre la data di cessazione
    update public.staff_contratti c
       set fine = new.data_cessazione
     where c.staff_id = new.id
       and (c.inizio is null or c.inizio <= new.data_cessazione)
       and (c.fine is null or c.fine > new.data_cessazione);
  end if;
  return null;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 13 — agganciata alle modifiche della data di cessazione
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace trigger staff_members_cessazione_accorcia
  after update of data_cessazione on public.staff_members
  for each row execute function public.staff_members_cessazione_accorcia();


-- ------------------------------------------------------------
-- PASSO 14 — la prima riga di contratto, copiata dalla scheda, per le
-- schede che hanno almeno una data e ancora nessuna riga (39 il 18/12).
-- inizio = hire_date (vuoto se manca, regola 61)
-- fine   = contract_end_date, o la cessazione se e' prima
-- tipo, qualifica, ore = quelli della scheda; protocollo vuoto;
-- ferie riportate 0; origine 'scheda'.
-- Ripetibile: una scheda che ha gia' righe non ne riceve altre.
-- Deve succedere: «Success. No rows returned» (le righe si contano in V4).
-- ------------------------------------------------------------
insert into public.staff_contratti (staff_id, inizio, fine, tipo, qualifica, ore, origine, note)
select m.id,
       m.hire_date,
       least(m.contract_end_date, m.data_cessazione),
       nullif(btrim(m.contract_type), ''),
       coalesce(nullif(btrim(m.job_title_value), ''), nullif(btrim(m.job_title), '')),
       m.weekly_hours,
       'scheda',
       'Ricavato dalla scheda con la migrazione 79'
  from public.staff_members m
 where (m.hire_date is not null or m.contract_end_date is not null)
   and not exists (select 1 from public.staff_contratti c where c.staff_id = m.id);


-- ------------------------------------------------------------
-- PASSO 15 — stip_ferie_situazione riscritta (stesse colonne di oggi,
-- la pagina Ferie non cambia).
-- Maturato = giorni coperti da un contratto nell'anno, fino a oggi al
--            massimo, × ferie annue ÷ giorni dell'anno
--            + ferie riportate dei contratti che cominciano nell'anno.
-- Goduto   = ferie godute registrate nell'anno.  Residuo = maturato − goduto.
-- Una scheda senza righe di contratto (gli extra senza date) fa come oggi:
-- le date della scheda, e senza date tutto l'anno fino a oggi.
-- Un inizio mancante vale 1° gennaio, come oggi.
-- Ora lavora coi permessi del database: chi non e' super admin non vede
-- i contratti, ma le ferie si calcolano su quelli lo stesso.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.stip_ferie_situazione(p_staff_id uuid, p_anno integer)
returns table (giorni_anno integer, giorni_servizio integer, giorni_ferie_annui numeric,
               maturato numeric, goduto numeric, residuo numeric)
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_inizio_anno date := make_date(p_anno, 1, 1);
  v_fine_anno   date := make_date(p_anno, 12, 31);
  v_giorni_anno integer;
  v_giorni_serv integer;
  v_ferie_annui numeric;
  v_riportate   numeric := 0;
  v_maturato    numeric;
  v_goduto      numeric;
  v_assunzione  date;
  v_cessazione  date;
  v_inizio      date;
  v_fine        date;
begin
  select coalesce(p.giorni_ferie_annui, 21)
    into v_ferie_annui
    from public.stip_profili p
   where p.staff_id = p_staff_id;
  if v_ferie_annui is null then
    v_ferie_annui := 21;
  end if;

  v_giorni_anno := (v_fine_anno - v_inizio_anno) + 1;

  if exists (select 1 from public.staff_contratti c where c.staff_id = p_staff_id) then
    -- staff_contratti: i giorni di tutti i contratti dell'anno (non si
    -- sovrappongono, passo 9: nessun giorno contato due volte)
    select coalesce(sum(greatest(0,
             least(coalesce(c.fine, v_fine_anno), v_fine_anno, current_date)
             - greatest(coalesce(c.inizio, v_inizio_anno), v_inizio_anno) + 1)), 0),
           coalesce(sum(c.ferie_riportate) filter (where c.inizio between v_inizio_anno and v_fine_anno), 0)
      into v_giorni_serv, v_riportate
      from public.staff_contratti c
     where c.staff_id = p_staff_id;
  else
    -- nessuna riga di contratto: come prima della migrazione 79
    select m.hire_date, m.contract_end_date
      into v_assunzione, v_cessazione
      from public.staff_members m
     where m.id = p_staff_id;
    v_inizio := greatest(v_inizio_anno, coalesce(v_assunzione, v_inizio_anno));
    v_fine   := least(v_fine_anno, coalesce(v_cessazione, v_fine_anno), current_date);
    if v_fine < v_inizio then
      v_giorni_serv := 0;
    else
      v_giorni_serv := (v_fine - v_inizio) + 1;
    end if;
  end if;

  v_maturato := round((v_giorni_serv::numeric * v_ferie_annui) / v_giorni_anno, 2) + v_riportate;

  select coalesce(sum(f.giorni), 0)
    into v_goduto
    from public.stip_ferie_movimenti f
   where f.staff_id = p_staff_id
     and extract(year from f.data_inizio) = p_anno;

  return query select
    v_giorni_anno,
    v_giorni_serv,
    v_ferie_annui,
    v_maturato,
    v_goduto,
    (v_maturato - v_goduto);
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 16 — dipendente_esame (78) conosce la quattordicesima tabella.
-- I contratti si cancellano insieme alla scheda e non bloccano: l'esame
-- li elenca nella pulizia («N contratti (storico)»). Non bloccano perche'
-- la scheda nuova creata da una UniLav ha sempre un contratto, e deve
-- potersi unire alla scheda Alias (passo 17).
-- E' il testo della 78 con due differenze: 'staff_contratti' nell'elenco
-- delle tabelle conosciute e la riga di pulizia numero 18.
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
  -- staff_contratti e' conosciuta (migrazione 79): pulizia, posto 18.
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
        'staff_dati_riservati', 'staff_contratti'])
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

  select count(*) into v_n from public.staff_contratti s where s.staff_id = p_staff_id;
  if v_n > 0 then
    posto := 18; genere := 'pulizia';
    testo := v_n || case when v_n = 1 then ' contratto (storico)' else ' contratti (storico)' end;
    return next;
  end if;

  return;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 17 — dipendente_fondi_in_alias (78) sposta anche i contratti.
-- I contratti della scheda nuova passano alla scheda Alias, uno per uno;
-- quelli che si sovrappongono a un contratto della scheda Alias si
-- scartano (vince la scheda Alias, come per gli altri dati) e se ne vanno
-- con la scheda nuova. La risposta dice quanti spostati e quanti scartati.
-- E' il testo della 78 con una sola aggiunta, prima della cancellazione.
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
  c record;
  v_spostati integer := 0;
  v_scartati integer := 0;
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

  -- staff_contratti (migrazione 79): passano alla scheda Alias quelli che
  -- non si sovrappongono ai suoi; gli altri se ne vanno con la scheda nuova
  for c in
    select x.id, x.inizio, x.fine
      from public.staff_contratti x
     where x.staff_id = p_nuova
     order by x.inizio nulls first
  loop
    if exists (select 1 from public.staff_contratti y
                where y.staff_id = p_alias
                  and daterange(y.inizio, y.fine, '[]') && daterange(c.inizio, c.fine, '[]')) then
      v_scartati := v_scartati + 1;
    else
      update public.staff_contratti x set staff_id = p_alias where x.id = c.id;
      v_spostati := v_spostati + 1;
    end if;
  end loop;

  delete from public.staff_members m where m.id = p_nuova;

  return 'Unite. Presi dalla scheda nuova: '
         || coalesce(nullif(array_to_string(v_presi, ', '), ''), 'niente')
         || '. Diversi, tenuti quelli della scheda Alias: '
         || coalesce(nullif(array_to_string(v_diversi, ', '), ''), 'niente') || '.'
         || case when v_spostati + v_scartati = 0 then ''
                 else ' Contratti spostati nella scheda Alias: ' || v_spostati
                      || case when v_scartati > 0
                              then '; scartati perché si sovrappongono ai suoi: ' || v_scartati
                              else '' end
                      || '.' end;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 18 — tolte a chi non ha il login (i due controlli anche a
-- tutti: li chiama solo il database)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function
  public.staff_contratti_periodi(uuid[]),
  public.stip_ferie_situazione(uuid, integer),
  public.staff_contratti_no_sovrapposti(),
  public.staff_members_cessazione_accorcia()
from public, anon;


-- ------------------------------------------------------------
-- PASSO 19 — date a chi ha il login: i periodi e le ferie
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function
  public.staff_contratti_periodi(uuid[]),
  public.stip_ferie_situazione(uuid, integer)
to authenticated;


-- ------------------------------------------------------------
-- PASSO 20 — i due controlli non li chiama nessuno a mano
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function
  public.staff_contratti_no_sovrapposti(),
  public.staff_members_cessazione_accorcia()
from authenticated;


-- ------------------------------------------------------------
-- PASSO 21 — l'API rilegge tabelle e funzioni
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- PASSO 22 — PROVA con schede finte, poi annullata
-- Prende due login veri: uno con Staff in modifica e senza Stipendi,
-- e il super admin. Crea 6 schede finte («PROVA79»), prova tutto nei
-- loro panni e controlla 20 casi. Poi rifiuta tutto con un errore
-- voluto: NIENTE resta salvato.
-- Le date della prova sono nel 2024 e nel 2025 (anni chiusi: il
-- risultato non dipende dal giorno in cui si esegue).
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
  v_a uuid := '79000000-0000-4000-8000-00000000000a';  -- rinnovi, cessazione, riassunzione
  v_b uuid := '79000000-0000-4000-8000-00000000000b';  -- scheda Alias
  v_n uuid := '79000000-0000-4000-8000-00000000000c';  -- scheda nuova da unire all'Alias
  v_d uuid := '79000000-0000-4000-8000-00000000000d';  -- nessun contratto (come gli extra)
  v_e uuid := '79000000-0000-4000-8000-00000000000e';  -- solo contratti: si elimina
  v_msg text;
  v_txt text;
  v_n_righe integer;
  v_casi integer := 0;
  f record;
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

  insert into public.staff_members (id, first_name, last_name, hire_date, contract_end_date) values
    (v_a, 'PROVA79', 'rinnovi', date '2025-01-01', date '2025-12-31'),
    (v_b, 'PROVA79', 'alias', null, null),
    (v_n, 'PROVA79', 'nuova', null, null),
    (v_d, 'PROVA79', 'extra', date '2025-03-01', null),
    (v_e, 'PROVA79', 'vuota', null, null);
  insert into public.staff_dati_riservati (staff_id) values (v_b);

  -- caso 1: il super admin registra due contratti annuali attaccati
  perform set_config('request.jwt.claims', json_build_object('sub', v_capo, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.staff_contratti (staff_id, inizio, fine, tipo, ore, protocollo, origine) values
    (v_a, date '2024-01-01', date '2024-12-31', 'determinato', 40, 'PROVA79-1', 'unilav');
  insert into public.staff_contratti (staff_id, inizio, fine, tipo, ore, ferie_riportate, origine) values
    (v_a, date '2025-01-01', date '2025-12-31', 'determinato', 40, 2, 'unilav');
  select count(*) into v_n_righe from public.staff_contratti where staff_id = v_a;
  execute format('set local role %I', v_io);
  if v_n_righe <> 2 then
    raise exception 'PROVA_FALLITA: caso 1 (due contratti attaccati): % righe', v_n_righe;
  end if;
  v_casi := v_casi + 1;

  -- caso 2: un contratto che si sovrappone e' rifiutato
  begin
    set local role authenticated;
    insert into public.staff_contratti (staff_id, inizio, fine) values (v_a, date '2024-12-31', date '2025-03-31');
    v_msg := 'salvato';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg is distinct from 'Contratto non salvato: si sovrappone al contratto dal 01/01/2024 al 31/12/2024 della stessa scheda.' then
    raise exception 'PROVA_FALLITA: caso 2 (sovrapposizione): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 3: allungare un contratto dentro il successivo e' rifiutato
  begin
    set local role authenticated;
    update public.staff_contratti set fine = date '2025-02-01' where staff_id = v_a and inizio = date '2024-01-01';
    v_msg := 'salvato';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like 'Contratto non salvato: si sovrappone al contratto dal 01/01/2025%' then
    raise exception 'PROVA_FALLITA: caso 3 (allungare dentro il successivo): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 4: un contratto nuovo senza inizio e' rifiutato (solo le righe
  -- ricavate dalla scheda possono non averlo)
  begin
    set local role authenticated;
    insert into public.staff_contratti (staff_id, inizio, fine, origine) values (v_e, null, date '2023-12-31', 'unilav');
    v_msg := 'salvato';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like '%staff_contratti_inizio_obbligatorio%' then
    raise exception 'PROVA_FALLITA: caso 4 (senza inizio): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 5: la fine prima dell'inizio e' rifiutata
  begin
    set local role authenticated;
    insert into public.staff_contratti (staff_id, inizio, fine) values (v_e, date '2023-05-01', date '2023-04-01');
    v_msg := 'salvato';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like '%staff_contratti_date_in_ordine%' then
    raise exception 'PROVA_FALLITA: caso 5 (fine prima dell''inizio): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 6: un contratto senza scadenza (indeterminato) dal 2026, poi uno
  -- nel 2030 e' rifiutato perche' cade dentro quello senza scadenza
  set local role authenticated;
  insert into public.staff_contratti (staff_id, inizio, fine, tipo) values (v_a, date '2026-01-01', null, 'indeterminato');
  begin
    insert into public.staff_contratti (staff_id, inizio, fine) values (v_a, date '2030-01-01', date '2030-12-31');
    v_msg := 'salvato';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg is distinct from 'Contratto non salvato: si sovrappone al contratto dal 01/01/2026 al (senza scadenza) della stessa scheda.' then
    raise exception 'PROVA_FALLITA: caso 6 (dentro un indeterminato): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 7: chi ha Staff non vede nessun contratto
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into v_n_righe from public.staff_contratti;
  execute format('set local role %I', v_io);
  if v_n_righe <> 0 then
    raise exception 'PROVA_FALLITA: caso 7 (chi ha Staff legge i contratti): % righe', v_n_righe;
  end if;
  v_casi := v_casi + 1;

  -- caso 8: chi ha Staff non scrive un contratto
  begin
    set local role authenticated;
    insert into public.staff_contratti (staff_id, inizio, fine) values (v_e, date '2023-01-01', date '2023-12-31');
    v_msg := 'scritto';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like '%row-level security%' then
    raise exception 'PROVA_FALLITA: caso 8 (chi ha Staff scrive un contratto): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 9: chi ha Staff non cancella un contratto (nessuna riga toccata)
  set local role authenticated;
  delete from public.staff_contratti where staff_id = v_a;
  execute format('set local role %I', v_io);
  select count(*) into v_n_righe from public.staff_contratti where staff_id = v_a;
  if v_n_righe <> 3 then
    raise exception 'PROVA_FALLITA: caso 9 (chi ha Staff cancella un contratto): restano % righe', v_n_righe;
  end if;
  v_casi := v_casi + 1;

  -- caso 10: chi ha Staff riceve i soli periodi
  set local role authenticated;
  select string_agg(coalesce(to_char(p.inizio, 'YYYY-MM-DD'), '?') || '..' || coalesce(to_char(p.fine, 'YYYY-MM-DD'), ''),
                    ' | ' order by p.inizio)
    into v_txt from public.staff_contratti_periodi(array[v_a, v_d]) p;
  execute format('set local role %I', v_io);
  if v_txt is distinct from '2024-01-01..2024-12-31 | 2025-01-01..2025-12-31 | 2026-01-01..' then
    raise exception 'PROVA_FALLITA: caso 10 (periodi per chi ha Staff): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 11: chi ha Staff registra la cessazione al 30/06/2025: il
  -- contratto 2025 finisce il 30/06; quello 2024 e quello dal 2026 restano
  set local role authenticated;
  update public.staff_members
     set data_cessazione = date '2025-06-30', contract_end_date = date '2025-06-30', is_active = false
   where id = v_a;
  execute format('set local role %I', v_io);
  select string_agg(to_char(c.inizio, 'YYYY-MM-DD') || '..' || coalesce(to_char(c.fine, 'YYYY-MM-DD'), ''),
                    ' | ' order by c.inizio)
    into v_txt from public.staff_contratti c where c.staff_id = v_a;
  if v_txt is distinct from '2024-01-01..2024-12-31 | 2025-01-01..2025-06-30 | 2026-01-01..' then
    raise exception 'PROVA_FALLITA: caso 11 (la cessazione accorcia): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 12: riassunzione dal 01/09/2025 (contratto nuovo); la riga
  -- accorciata resta com'e'
  perform set_config('request.jwt.claims', json_build_object('sub', v_capo, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.staff_contratti (staff_id, inizio, fine, tipo) values (v_a, date '2025-09-01', date '2025-12-31', 'determinato');
  execute format('set local role %I', v_io);
  if not exists (select 1 from public.staff_contratti c where c.staff_id = v_a
                   and c.inizio = date '2025-01-01' and c.fine = date '2025-06-30') then
    raise exception 'PROVA_FALLITA: caso 12 (riassunzione)';
  end if;
  v_casi := v_casi + 1;

  -- caso 13: le ferie 2025, chieste da chi ha Staff: 181 + 122 giorni
  -- di contratto, 21 ferie annue, 2 riportate, 1 goduta
  --   (303 × 21 ÷ 365 = 17,43) + 2 = 19,43; residuo 18,43
  insert into public.stip_ferie_movimenti (staff_id, data_inizio, giorni) values (v_a, date '2025-08-04', 1);
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select * into f from public.stip_ferie_situazione(v_a, 2025);
  execute format('set local role %I', v_io);
  if f.giorni_anno <> 365 or f.giorni_servizio <> 303 or f.giorni_ferie_annui <> 21
     or f.maturato <> 19.43 or f.goduto <> 1 or f.residuo <> 18.43 then
    raise exception 'PROVA_FALLITA: caso 13 (ferie da piu'' contratti): % / % / % / % / % / %',
      f.giorni_anno, f.giorni_servizio, f.giorni_ferie_annui, f.maturato, f.goduto, f.residuo;
  end if;
  v_casi := v_casi + 1;

  -- caso 14: le ferie 2024 della stessa scheda: anno bisestile, il
  -- riporto del 2025 non conta (366 giorni → 21,00)
  set local role authenticated;
  select * into f from public.stip_ferie_situazione(v_a, 2024);
  execute format('set local role %I', v_io);
  if f.giorni_anno <> 366 or f.giorni_servizio <> 366 or f.maturato <> 21 or f.residuo <> 21 then
    raise exception 'PROVA_FALLITA: caso 14 (ferie 2024): % / % / %', f.giorni_servizio, f.maturato, f.residuo;
  end if;
  v_casi := v_casi + 1;

  -- caso 15: una scheda senza contratti fa come prima della 79: dal
  -- 01/03/2025 a fine anno = 306 giorni → 17,61
  set local role authenticated;
  select * into f from public.stip_ferie_situazione(v_d, 2025);
  execute format('set local role %I', v_io);
  if f.giorni_servizio <> 306 or f.maturato <> 17.61 then
    raise exception 'PROVA_FALLITA: caso 15 (ferie senza contratti): % / %', f.giorni_servizio, f.maturato;
  end if;
  v_casi := v_casi + 1;

  -- caso 16: l'esame elenca i contratti nella pulizia, non come storia
  -- sconosciuta; la scheda con soli contratti si elimina e i contratti
  -- se ne vanno con lei
  insert into public.staff_contratti (staff_id, inizio, fine) values
    (v_e, date '2024-01-01', date '2024-12-31'), (v_e, date '2025-01-01', date '2025-12-31');
  set local role authenticated;
  select string_agg(e.genere || ': ' || e.testo, ' | ' order by e.posto) into v_txt from public.dipendente_esame(v_e) e;
  execute format('set local role %I', v_io);
  if v_txt is distinct from 'pulizia: 2 contratti (storico)' then
    raise exception 'PROVA_FALLITA: caso 16a (esame con i contratti): «%»', v_txt;
  end if;
  begin
    set local role authenticated;
    delete from public.staff_members where id = v_e;
    v_msg := 'eliminata';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg <> 'eliminata'
     or exists (select 1 from public.staff_members where id = v_e)
     or exists (select 1 from public.staff_contratti where staff_id = v_e) then
    raise exception 'PROVA_FALLITA: caso 16b (eliminare la scheda con soli contratti): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 17: l'esame della scheda A: la ferie goduta e la cessazione sono
  -- storia, i 4 contratti pulizia, nessuna «tabella non ancora prevista»
  set local role authenticated;
  select string_agg(e.genere || ': ' || e.testo, ' | ' order by e.posto) into v_txt from public.dipendente_esame(v_a) e;
  execute format('set local role %I', v_io);
  if v_txt is distinct from 'storia: cessazione registrata (30/06/2025) | storia: ferie godute registrate | pulizia: 4 contratti (storico)' then
    raise exception 'PROVA_FALLITA: caso 17 (esame della scheda con storia): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 18: unire la scheda nuova all'Alias: il contratto 2025 si
  -- sovrappone a quello dell'Alias e si scarta, il 2026 passa all'Alias.
  -- Due schede diverse possono avere contratti con le stesse date.
  perform set_config('request.jwt.claims', json_build_object('sub', v_capo, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.staff_contratti (staff_id, inizio, fine) values (v_b, date '2025-01-01', date '2025-12-31');
  insert into public.staff_contratti (staff_id, inizio, fine) values
    (v_n, date '2025-01-01', date '2025-12-31'), (v_n, date '2026-01-01', date '2026-12-31');
  select public.dipendente_fondi_in_alias(v_n, v_b) into v_txt;
  execute format('set local role %I', v_io);
  if v_txt is distinct from 'Unite. Presi dalla scheda nuova: nome vero, cognome vero. Diversi, tenuti quelli della scheda Alias: niente. Contratti spostati nella scheda Alias: 1; scartati perché si sovrappongono ai suoi: 1.'
     or exists (select 1 from public.staff_members where id = v_n)
     or exists (select 1 from public.staff_contratti where staff_id = v_n)
     or (select string_agg(to_char(c.inizio, 'YYYY'), ',' order by c.inizio) from public.staff_contratti c where c.staff_id = v_b)
        is distinct from '2025,2026' then
    raise exception 'PROVA_FALLITA: caso 18 (unire con i contratti): «%»', v_txt;
  end if;
  v_casi := v_casi + 1;

  -- caso 19: chi ha Staff non chiama a mano i due controlli
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  begin
    set local role authenticated;
    perform public.staff_members_cessazione_accorcia();
    v_msg := 'chiamata';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like '%permission denied%' then
    raise exception 'PROVA_FALLITA: caso 19 (controllo chiamato a mano): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  -- caso 20: chi non ha il login non riceve i periodi
  begin
    set local role anon;
    perform * from public.staff_contratti_periodi(null);
    v_msg := 'letti';
  exception when others then v_msg := sqlerrm;
  end;
  execute format('set local role %I', v_io);
  if v_msg not like '%permission denied%' then
    raise exception 'PROVA_FALLITA: caso 20 (periodi senza login): «%»', v_msg;
  end if;
  v_casi := v_casi + 1;

  raise exception 'PROVA_OK — % casi su 20; niente e'' stato salvato', v_casi;
end
$$;


-- ------------------------------------------------------------
-- V1 — la tabella: regole, permessi, la regola uguale a quella di
-- staff_dati_riservati
-- Salvare come: Migrazione_79_v1.csv
-- DEVE SUCCEDERE: 1 riga
--   rls sì | regole 1 | come_riservati sì | senza_login niente |
--   con_login DELETE,INSERT,SELECT,UPDATE | controlli staff_contratti_no_sovrapposti, staff_contratti_updated_at
-- ------------------------------------------------------------
select case when t.relrowsecurity then 'sì' else 'no' end as rls,
       (select count(*) from pg_policies p where p.schemaname = 'public' and p.tablename = 'staff_contratti') as regole,
       case when exists (
              select 1 from pg_policies p, pg_policies q
               where p.schemaname = 'public' and p.tablename = 'staff_contratti'
                 and q.schemaname = 'public' and q.tablename = 'staff_dati_riservati'
                 and p.cmd = q.cmd and p.roles = q.roles
                 and p.qual = q.qual and p.with_check = q.with_check)
            then 'sì' else 'no' end as come_riservati,
       coalesce((select string_agg(g.privilege_type, ',' order by g.privilege_type)
                   from information_schema.role_table_grants g
                  where g.table_schema = 'public' and g.table_name = 'staff_contratti'
                    and g.grantee = 'anon'), 'niente') as senza_login,
       (select string_agg(g.privilege_type, ',' order by g.privilege_type)
          from information_schema.role_table_grants g
         where g.table_schema = 'public' and g.table_name = 'staff_contratti'
           and g.grantee = 'authenticated') as con_login,
       (select string_agg(g.tgname, ', ' order by g.tgname) from pg_trigger g
         where g.tgrelid = t.oid and not g.tgisinternal) as controlli
from pg_class t
where t.oid = to_regclass('public.staff_contratti');


-- ------------------------------------------------------------
-- V2 — le funzioni e chi puo' chiamarle
-- Salvare come: Migrazione_79_v2.csv
-- DEVE SUCCEDERE: 6 righe
--   dipendente_esame                    definer sì  con_login sì  senza_login no  contratti sì
--   dipendente_fondi_in_alias           definer no  con_login sì  senza_login no  contratti sì
--   staff_contratti_no_sovrapposti      definer sì  con_login no  senza_login no  contratti sì
--   staff_contratti_periodi             definer sì  con_login sì  senza_login no  contratti sì
--   staff_members_cessazione_accorcia   definer sì  con_login no  senza_login no  contratti sì
--   stip_ferie_situazione               definer sì  con_login sì  senza_login no  contratti sì
-- ------------------------------------------------------------
select p.proname::text as funzione,
       case when p.prosecdef then 'sì' else 'no' end as definer,
       case when has_function_privilege('authenticated', p.oid, 'execute') then 'sì' else 'no' end as con_login,
       case when has_function_privilege('anon', p.oid, 'execute') then 'sì' else 'no' end as senza_login,
       case when p.prosrc like '%staff_contratti%' then 'sì' else 'no' end as contratti
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and p.proname in ('dipendente_esame', 'dipendente_fondi_in_alias', 'staff_contratti_no_sovrapposti',
                    'staff_contratti_periodi', 'staff_members_cessazione_accorcia', 'stip_ferie_situazione')
order by 1;


-- ------------------------------------------------------------
-- V3 — i controlli sulla tabella delle schede, e la prova non ha
-- lasciato niente
-- Salvare come: Migrazione_79_v3.csv
-- DEVE SUCCEDERE: 1 riga
--   controlli: staff_members_cessazione_accorcia, staff_members_controlla_eliminazione,
--              staff_members_custodisci_riservati, staff_members_updated_at
--   schede_di_prova_rimaste 0 | contratti_di_prova_rimasti 0
-- ------------------------------------------------------------
select (select string_agg(g.tgname, ', ' order by g.tgname) from pg_trigger g
         where g.tgrelid = to_regclass('public.staff_members') and not g.tgisinternal) as controlli,
       (select count(*) from public.staff_members m
         where m.first_name = 'PROVA79' or m.id::text like '79000000-0000-4000-8000-%') as schede_di_prova_rimaste,
       (select count(*) from public.staff_contratti c
         where c.staff_id::text like '79000000-0000-4000-8000-%' or c.protocollo like 'PROVA79%') as contratti_di_prova_rimasti;


-- ------------------------------------------------------------
-- V4 — la prima riga di contratto confrontata con la scheda (sola
-- lettura, solo numeri)
-- Salvare come: Migrazione_79_v4.csv
-- DEVE SUCCEDERE: 1 riga
--   righe 39 | schede_con_righe 39 | di_origine_scheda 39 | senza_inizio 1 |
--   senza_fine 0 | schede_con_date_senza_righe 0 | schede_senza_date_con_righe 0 |
--   righe_diverse_dalla_scheda 0
--   (righe 39 e 39 schede se nessuno ha creato schede con date dal 18/12;
--   se i numeri sono altri, mandare il CSV a Claude)
-- ------------------------------------------------------------
select (select count(*) from public.staff_contratti) as righe,
       (select count(distinct c.staff_id) from public.staff_contratti c) as schede_con_righe,
       (select count(*) from public.staff_contratti c where c.origine = 'scheda') as di_origine_scheda,
       (select count(*) from public.staff_contratti c where c.inizio is null) as senza_inizio,
       (select count(*) from public.staff_contratti c where c.fine is null) as senza_fine,
       (select count(*) from public.staff_members m
         where (m.hire_date is not null or m.contract_end_date is not null)
           and not exists (select 1 from public.staff_contratti c where c.staff_id = m.id)) as schede_con_date_senza_righe,
       (select count(*) from public.staff_members m
         where m.hire_date is null and m.contract_end_date is null
           and exists (select 1 from public.staff_contratti c where c.staff_id = m.id)) as schede_senza_date_con_righe,
       (select count(*) from public.staff_contratti c
          join public.staff_members m on m.id = c.staff_id
         where c.origine = 'scheda'
           and (c.inizio is distinct from m.hire_date
                or c.fine is distinct from least(m.contract_end_date, m.data_cessazione)
                or c.tipo is distinct from nullif(btrim(m.contract_type), '')
                or c.ore is distinct from m.weekly_hours)) as righe_diverse_dalla_scheda;


-- ------------------------------------------------------------
-- V5 — l'esame su tutte le schede vere (sola lettura), come il V4
-- della 78
-- Salvare come: Migrazione_79_v5.csv
-- Costo: piccolo (una decina di conteggi per scheda, sugli indici)
-- DEVE SUCCEDERE: 1 riga, nessun errore, gli stessi numeri del V4 della
--   78 (Migrazione_78_v4.csv): 59 / 54 / 5. I contratti sono pulizia:
--   non cambiano chi ha storia. Se i numeri sono altri, mandare il CSV a
--   Claude: nessun dato e' stato toccato.
-- ------------------------------------------------------------
select count(*) as schede,
       count(*) filter (where exists (select 1 from public.dipendente_esame(m.id) e where e.genere = 'storia')) as con_storia,
       count(*) filter (where not exists (select 1 from public.dipendente_esame(m.id) e where e.genere = 'storia')) as eliminabili
from public.staff_members m;


-- ------------------------------------------------------------
-- V6 — le ferie 2026 di tutte le schede: la funzione nuova contro il
-- calcolo di prima (lettura G1), rifatto qui dentro. Solo numeri.
-- Salvare come: Migrazione_79_v6.csv
-- Costo: piccolo (59 schede, una chiamata ciascuna)
-- DEVE SUCCEDERE: 1 riga   schede 59 | uguali 59 | diverse 0
--   (le righe di contratto sono la copia della scheda: le ferie non
--   devono cambiare per nessuno). Se «diverse» non e' 0, mandare il CSV
--   a Claude: nessun dato e' stato toccato.
-- ------------------------------------------------------------
with prima as (
  select m.id,
         greatest(0, least(date '2026-12-31', coalesce(m.contract_end_date, date '2026-12-31'), current_date)
                     - greatest(date '2026-01-01', coalesce(m.hire_date, date '2026-01-01')) + 1) as giorni_prima
    from public.staff_members m
), confronto as (
  select p.id, p.giorni_prima, f.giorni_servizio, f.maturato,
         round(p.giorni_prima::numeric * f.giorni_ferie_annui / 365, 2) as maturato_prima
    from prima p
    cross join lateral public.stip_ferie_situazione(p.id, 2026) f
)
select count(*) as schede,
       count(*) filter (where c.giorni_servizio = c.giorni_prima and c.maturato = c.maturato_prima) as uguali,
       count(*) filter (where c.giorni_servizio <> c.giorni_prima or c.maturato <> c.maturato_prima) as diverse
from confronto c;
