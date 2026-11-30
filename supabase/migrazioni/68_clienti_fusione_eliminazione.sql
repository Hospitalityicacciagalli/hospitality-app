-- ============================================================
-- MIGRAZIONE 68 — FUSIONE ED ELIMINAZIONE DEI CLIENTI
-- 25 novembre 2026 (disegno: 0.6 v76 sessione 2; decisioni di
-- Florestano del 24 e 25/11; letture Fusione_F1…F8 e G1)
--
-- UN MECCANISMO SOLO, tre gesti, un verbale:
--   * FONDI (N a 1) — stessa persona. Si sceglie la scheda che resta
--     e, campo per campo, i valori. Si spostano prenotazioni (da
--     intestatario e da collegato), eventi, allergeni, consensi,
--     legame HiC e i «no»; le schede assorbite diventano LAPIDI
--     (merged_into + is_active = false: spariscono da ogni ricerca).
--   * ELIMINA CON SPOSTAMENTO — la scheda è usata ma non è una persona
--     (o è sbagliata): si spostano SOLO prenotazioni ed eventi.
--     Allergeni e consensi restano sulla lapide, invisibili (decisione
--     2 del 24/11). Una scheda legata a HiC non si elimina: si fonde.
--   * ELIMINA DAVVERO — solo una scheda che nessuno usa. Si cancella
--     tutto, consensi compresi (decisione D del 19/11); resta solo
--     «chi e quando», senza dati personali (decisione 3 del 24/11).
--   * ANNULLA FUSIONE — riporta indietro ciò che il verbale ha
--     spostato e che punta ancora alla superstite; ricrea le righe
--     tolte; restituisce alla superstite i valori di prima solo nei
--     campi non modificati dopo (decisione 6 del 24/11).
--
-- FIRMA: sempre col PIN (gettone obbligatorio, anche col login
-- personale — decisione 1 del 24/11) e permesso Clienti = modifica di
-- CHI FIRMA. Si riusano firmatario() e permesso_utente() così come
-- sono (regola 31).
--
-- SCONTRI (F3): stessa prenotazione → vince l'ordine più basso (resta
-- l'intestatario); stesso allergene → vince la gravità maggiore e le
-- note si uniscono; stesso tipo di consenso → vince la decisione più
-- recente. L'altra riga finisce intera nel verbale.
--
-- CHI PUNTA A customers si legge dal catalogo al momento (regola 58):
-- se una tabella che la funzione non conosce ha dati delle schede da
-- fondere, la fusione si RIFIUTA invece di lasciare legami sulla
-- lapide. «Usata» per l'eliminazione = qualunque riga di qualunque
-- tabella che punta, tranne allergeni, consensi e «no» (dati della
-- scheda stessa), più la presenza nel verbale.
--
-- NELLO STESSO RILASCIO:
--   * il verbale si chiude in scrittura: lo scrivono solo le funzioni
--     (F5: oggi è scrivibile da chiunque abbia il login);
--   * niente più cancellazione diretta di customers (decisione 8);
--   * daily_reservations (vista, G1) chiusa in scrittura (decisione 9);
--   * gli 8 pasti gift card senza la riga ordine 0 in
--     prenotazione_clienti la ricevono (decisione 10, 0.4 v77).
--
-- Si esegue UN PASSO ALLA VOLTA, in ordine. Tutto ripetibile.
-- I passi con «create or replace function» vanno copiati per intero,
-- fino a «$fn$;».
-- ⚠️ Il SQL Editor può mostrare l'avviso «destructive operations»
-- (per le parole delete/drop dentro le funzioni e nelle regole di
-- accesso): è atteso, si va avanti con «Run».
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: chi punta a customers, ADESSO.
-- PREVISIONE: 10 righe, le stesse di Fusione_F1 (25/11):
--   customer_allergens.customer_id, customers.merged_into,
--   customers_fusioni.sopravvissuto_id, customers_non_fusioni.a_id e
--   .b_id, eventi.cliente_id, gdpr_consents.customer_id,
--   hic_clienti_legame.customer_id, prenotazione_clienti.cliente_id,
--   reservations.customer_id.
-- ⚠️ FERMARSI e mandarmi il CSV se le righe sono diverse da queste
-- dieci: la funzione di fusione conosce solo queste (con una tabella
-- nuova piena di dati rifiuterebbe di fondere, ma va saputo prima).
-- ------------------------------------------------------------
select c.conrelid::regclass::text as tabella,
       a.attname as colonna,
       case c.confdeltype
         when 'a' then 'blocca' when 'r' then 'blocca'
         when 'c' then 'cancella anche loro' when 'n' then 'svuota il campo'
         when 'd' then 'mette il valore di base'
       end as se_si_cancella
from pg_constraint c
join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
where c.contype = 'f'
  and c.confrelid = 'public.customers'::regclass
order by 1, 2;


-- ------------------------------------------------------------
-- PASSO 0-BIS — sola lettura: le prenotazioni il cui intestatario
-- (reservations.customer_id) NON ha la sua riga in
-- prenotazione_clienti.
-- PREVISIONE:
--   senza_nessuna_riga = 8 (i pasti gift card, S5 del 23/11; forse 9–10
--     se nel frattempo ne sono stati creati altri dalla pagina Gift card)
--   con_altre_righe    = 0
-- ⚠️ FERMARSI se «con_altre_righe» non è 0: il passo 20 riempie solo le
-- prenotazioni SENZA nessuna riga, le altre vanno guardate a mano.
-- ------------------------------------------------------------
select
  count(*) filter (where not exists (
    select 1 from public.prenotazione_clienti pc where pc.prenotazione_id = r.id)) as senza_nessuna_riga,
  count(*) filter (where exists (
    select 1 from public.prenotazione_clienti pc where pc.prenotazione_id = r.id)) as con_altre_righe
from public.reservations r
where r.customer_id is not null
  and not exists (
    select 1 from public.prenotazione_clienti pc
    where pc.prenotazione_id = r.id and pc.cliente_id = r.customer_id);


-- ------------------------------------------------------------
-- PASSO 1 — il verbale: tipo, fotografia DOPO, annullamento.
-- ------------------------------------------------------------
alter table public.customers_fusioni
  add column if not exists tipo text not null default 'fusione',
  add column if not exists sopravvissuto_dopo jsonb,
  add column if not exists annullata_il timestamptz,
  add column if not exists annullata_da uuid,
  add column if not exists annullata_da_nome text;

-- PASSO 2 — i due tipi ammessi.
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'customers_fusioni_tipo_check') then
    alter table public.customers_fusioni
      add constraint customers_fusioni_tipo_check check (tipo in ('fusione', 'spostamento'));
  end if;
end $$;

-- ------------------------------------------------------------
-- PASSO 3 — i legami del verbale: che cosa è successo alla riga e,
-- quando la riga è stata tolta o cambiata, la riga INTERA di prima.
--   spostata   = cambiato solo il puntatore (valore_prima → valore_dopo)
--   tolta      = riga cancellata perché doppia (riga_prima = la riga)
--   modificata = riga cambiata in altri campi (riga_prima = la riga)
--   creata     = riga nuova («no» ripuntato; riga_prima = la riga nuova)
-- ------------------------------------------------------------
alter table public.customers_fusioni_legami
  add column if not exists azione text not null default 'spostata',
  add column if not exists riga_prima jsonb;

-- PASSO 4
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'customers_fusioni_legami_azione_check') then
    alter table public.customers_fusioni_legami
      add constraint customers_fusioni_legami_azione_check
      check (azione in ('spostata', 'tolta', 'modificata', 'creata'));
  end if;
end $$;

-- ------------------------------------------------------------
-- PASSO 5 — traccia delle eliminazioni vere: chi e quando, nessun
-- dato personale (decisione 3 del 24/11). «origine» è solo la
-- provenienza della scheda (manual, import_excel, hotel_in_cloud…).
-- ------------------------------------------------------------
create table if not exists public.clienti_eliminazioni (
  id bigserial primary key,
  eliminata_il timestamptz not null default now(),
  eliminata_da uuid,
  eliminata_da_nome text,
  origine text
);

-- PASSO 6
alter table public.clienti_eliminazioni enable row level security;

-- ------------------------------------------------------------
-- PASSO 7 — regole di accesso del verbale: SOLO LETTURA per chi ha
-- fatto il login. Oggi (F5) le quattro tabelle hanno una regola «ALL»
-- che permette a chiunque di scriverci: si tolgono e si mette la sola
-- lettura. Scrivono soltanto le funzioni firmate.
-- ------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['customers_fusioni', 'customers_fusioni_schede',
                           'customers_fusioni_legami', 'customers_non_fusioni',
                           'clienti_eliminazioni']
  loop
    execute format('drop policy if exists %I on public.%I', t || '_authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_lettura', t);
    execute format('create policy %I on public.%I for select to authenticated using (true)',
                   t || '_lettura', t);
  end loop;
end $$;

-- PASSO 8 — e i diritti di tabella (la regola 66 ha insegnato che
-- contano anche questi, non solo le regole di accesso).
revoke insert, update, delete, truncate on table
  public.customers_fusioni, public.customers_fusioni_schede,
  public.customers_fusioni_legami, public.customers_non_fusioni,
  public.clienti_eliminazioni
  from anon, authenticated;

-- PASSO 9
grant select on table
  public.customers_fusioni, public.customers_fusioni_schede,
  public.customers_fusioni_legami, public.customers_non_fusioni,
  public.clienti_eliminazioni
  to authenticated;

-- ------------------------------------------------------------
-- PASSO 10 — niente più cancellazione diretta di una scheda cliente
-- (decisione 8). F5: non c'era già nessuna regola di cancellazione,
-- quindi la RLS la bloccava in silenzio; ora la chiude anche il
-- diritto. Si cancella solo da cliente_elimina (firmata).
-- ------------------------------------------------------------
revoke delete, truncate on table public.customers from anon, authenticated;

-- PASSO 11 — daily_reservations è una vista (G1), nessun file la usa:
-- chiusa in scrittura (decisione 9). La lettura resta.
revoke insert, update, delete, truncate on table public.daily_reservations from anon, authenticated;


-- =====================================================================
-- LE FUNZIONI
-- =====================================================================

-- ------------------------------------------------------------
-- PASSO 12 — il nome di chi firma (lo stesso calcolo di
-- apri_elevazione, migrazione 60). Interna.
-- ------------------------------------------------------------
create or replace function public.clienti_nome_utente(p_user_id uuid)
returns text
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select coalesce(up.display_name, up.first_name || ' ' || up.last_name)
  from public.user_profiles up
  where up.id = p_user_id;
$fn$;

-- PASSO 13
revoke execute on function public.clienti_nome_utente(uuid) from public, anon, authenticated;

-- ------------------------------------------------------------
-- PASSO 14 — chi firma, col PIN OBBLIGATORIO, e Clienti = modifica.
-- Riusa firmatario() (migrazione 60) e permesso_utente() (59).
-- Interna.
-- ------------------------------------------------------------
create or replace function public.clienti_firma_modifica(p_gettone uuid)
returns uuid
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_firma uuid;
begin
  if p_gettone is null then
    raise exception 'Per questa operazione serve la firma col PIN.';
  end if;
  v_firma := public.firmatario(p_gettone);
  if public.permesso_utente(v_firma, 'clienti') <> 'write' then
    raise exception 'Serve il permesso Clienti in modifica.';
  end if;
  return v_firma;
end;
$fn$;

-- PASSO 15
revoke execute on function public.clienti_firma_modifica(uuid) from public, anon, authenticated;

-- ------------------------------------------------------------
-- PASSO 16 — chi usa una scheda: una riga per ogni tabella che ha
-- dati di quella scheda. Le tabelle si leggono dal catalogo ADESSO
-- (regola 58); in più il verbale, che di proposito non ha chiavi
-- esterne. «conta_come_uso» = falso per allergeni, consensi e «no»:
-- sono dati della scheda, si cancellano con lei.
-- Gira con i permessi di chi la chiama (la usa la scheda cliente per
-- mostrare «questa scheda è usata da…»); cliente_elimina la chiama
-- dall'interno e vede tutto.
-- ------------------------------------------------------------
create or replace function public.cliente_usi(p_cliente uuid)
returns table(tabella text, colonna text, righe bigint, conta_come_uso boolean)
language plpgsql
stable
set search_path to 'public'
as $fn$
declare
  r record;
  v_n bigint;
begin
  for r in
    select c.conrelid::regclass::text as t, a.attname::text as col
    from pg_constraint c
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    where c.contype = 'f'
      and c.confrelid = 'public.customers'::regclass
      and array_length(c.conkey, 1) = 1
    order by 1, 2
  loop
    execute format('select count(*) from %s where %I = $1', r.t, r.col)
      into v_n
      using p_cliente;
    if v_n > 0 then
      tabella := r.t;
      colonna := r.col;
      righe := v_n;
      conta_come_uso := r.t not in ('customer_allergens', 'gdpr_consents', 'customers_non_fusioni');
      return next;
    end if;
  end loop;

  select count(*) into v_n from public.customers_fusioni_schede s where s.perdente_id = p_cliente;
  if v_n > 0 then
    tabella := 'customers_fusioni_schede'; colonna := 'perdente_id';
    righe := v_n; conta_come_uso := true;
    return next;
  end if;
  select count(*) into v_n from public.customers_fusioni_legami l where l.perdente_id = p_cliente;
  if v_n > 0 then
    tabella := 'customers_fusioni_legami'; colonna := 'perdente_id';
    righe := v_n; conta_come_uso := true;
    return next;
  end if;
end;
$fn$;

-- PASSO 17
revoke execute on function public.cliente_usi(uuid) from public, anon;

-- PASSO 18
grant execute on function public.cliente_usi(uuid) to authenticated;

-- ------------------------------------------------------------
-- PASSO 19 — FONDI (e «elimina con spostamento»).
--   p_superstite : la scheda che resta
--   p_assorbite  : le schede che diventano lapidi (una o più)
--   p_campi      : {"first_name": "...", "phone": "...", ...} — i
--                  valori scelti campo per campo (solo in fusione).
--                  Un campo assente resta quello della superstite.
--   p_modo       : 'fusione' (stessa persona: si sposta tutto) o
--                  'spostamento' (si spostano solo prenotazioni ed
--                  eventi; una scheda sola; nessun campo).
--   p_nota       : facoltativa, resta nel verbale.
-- Restituisce l'id del verbale. O riesce tutto o non cambia niente.
-- ------------------------------------------------------------
create or replace function public.clienti_fondi(
  p_gettone uuid,
  p_superstite uuid,
  p_assorbite uuid[],
  p_campi jsonb,
  p_modo text,
  p_nota text
)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_firma uuid;
  v_nome text;
  v_fusione uuid;
  v_modo text := coalesce(p_modo, 'fusione');
  v_b uuid;
  v_s record;
  v_tmp record;
  r record;
  v_altra record;
  v_ignote text[] := '{}';
  v_c_e boolean;
  v_noti text[] := array[
    'reservations.customer_id', 'prenotazione_clienti.cliente_id',
    'eventi.cliente_id', 'customers.merged_into',
    'customers_fusioni.sopravvissuto_id', 'customer_allergens.customer_id',
    'gdpr_consents.customer_id', 'hic_clienti_legame.customer_id',
    'customers_non_fusioni.a_id', 'customers_non_fusioni.b_id'];
  v_campi_ammessi text[] := array[
    'first_name', 'last_name', 'phone', 'email', 'address', 'city',
    'province', 'zip_code', 'country', 'notes', 'note_interne',
    'category', 'preferred_language', 'preferenza_posto', 'allergie_cliente'];
  v_k text;
  v_v text;
  v_vince_b boolean;
  v_rango_b integer;
  v_rango_s integer;
  v_note text;
  v_altro uuid;
  v_a uuid;
  v_bb uuid;
begin
  v_firma := public.clienti_firma_modifica(p_gettone);
  v_nome := public.clienti_nome_utente(v_firma);

  -- controlli sui parametri
  if v_modo not in ('fusione', 'spostamento') then
    raise exception 'Modo sconosciuto: %.', v_modo;
  end if;
  if p_superstite is null or p_assorbite is null or coalesce(array_length(p_assorbite, 1), 0) = 0 then
    raise exception 'Scegli la scheda che resta e almeno una scheda da unire.';
  end if;
  if p_superstite = any (p_assorbite) then
    raise exception 'La scheda che resta non può essere anche fra quelle da unire.';
  end if;
  if (select count(distinct x) from unnest(p_assorbite) x) <> array_length(p_assorbite, 1)
     or exists (select 1 from unnest(p_assorbite) x where x is null) then
    raise exception 'Una scheda compare due volte fra quelle da unire.';
  end if;
  if v_modo = 'spostamento' then
    if array_length(p_assorbite, 1) <> 1 then
      raise exception 'Si elimina una scheda alla volta.';
    end if;
    if p_campi is not null and p_campi <> '{}'::jsonb then
      raise exception 'Eliminando una scheda non si cambiano i dati di quella che resta.';
    end if;
  end if;

  -- blocco delle schede, sempre nello stesso ordine
  perform 1 from public.customers c
    where c.id = p_superstite or c.id = any (p_assorbite)
    order by c.id
    for update;

  select * into v_s from public.customers c where c.id = p_superstite;
  if not found then
    raise exception 'La scheda che resta non esiste più: ricarica la pagina.';
  end if;
  if v_s.merged_into is not null then
    raise exception 'La scheda che resta è a sua volta unita a un''altra: ricarica la pagina.';
  end if;
  if v_s.is_active is false then
    raise exception 'La scheda che resta è disattivata: riattivala prima.';
  end if;
  if (select count(*) from public.customers c where c.id = any (p_assorbite)) <> array_length(p_assorbite, 1) then
    raise exception 'Una delle schede da unire non esiste più: ricarica la pagina.';
  end if;
  if exists (select 1 from public.customers c where c.id = any (p_assorbite) and c.merged_into is not null) then
    raise exception 'Una delle schede da unire è già stata unita a un''altra: ricarica la pagina.';
  end if;

  -- tabelle che puntano alle schede e che questa funzione NON conosce
  -- (regola 58): se hanno dati, si rifiuta.
  for r in
    select c.conrelid::regclass::text as t, a.attname::text as col
    from pg_constraint c
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    where c.contype = 'f'
      and c.confrelid = 'public.customers'::regclass
      and array_length(c.conkey, 1) = 1
  loop
    if not ((r.t || '.' || r.col) = any (v_noti)) then
      execute format('select exists (select 1 from %s where %I = any ($1))', r.t, r.col)
        into v_c_e
        using p_assorbite;
      if v_c_e then
        v_ignote := v_ignote || (r.t || '.' || r.col);
      end if;
    end if;
  end loop;
  if array_length(v_ignote, 1) > 0 then
    raise exception 'Le schede da unire hanno dati in una tabella che la fusione non conosce ancora (%): non si unisce. Avvisa chi cura il programma.', array_to_string(v_ignote, ', ');
  end if;

  if v_modo = 'spostamento' and exists (
       select 1 from public.hic_clienti_legame l where l.customer_id = any (p_assorbite)) then
    raise exception 'Questa scheda è collegata a un ospite di Hotel in Cloud: è una persona, non si elimina. Uniscila alla scheda giusta.';
  end if;

  -- campi scelti: solo quelli ammessi, nome e cognome mai vuoti
  if p_campi is not null then
    if jsonb_typeof(p_campi) <> 'object' then
      raise exception 'I campi scelti non sono nel formato atteso.';
    end if;
    for v_k in select jsonb_object_keys(p_campi) loop
      if not (v_k = any (v_campi_ammessi)) then
        raise exception 'Il campo % non si sceglie nella fusione.', v_k;
      end if;
    end loop;
    if (p_campi ? 'first_name' and btrim(coalesce(p_campi ->> 'first_name', '')) = '')
       or (p_campi ? 'last_name' and btrim(coalesce(p_campi ->> 'last_name', '')) = '') then
      raise exception 'Nome e cognome non possono restare vuoti.';
    end if;
  end if;

  -- il verbale
  insert into public.customers_fusioni (sopravvissuto_id, sopravvissuto_prima, nota, fuso_da, fuso_da_nome, tipo)
    values (p_superstite, to_jsonb(v_s), nullif(btrim(coalesce(p_nota, '')), ''), v_firma, v_nome, v_modo)
    returning id into v_fusione;

  foreach v_b in array p_assorbite loop

    -- fotografia della scheda (con allergeni e consensi)
    insert into public.customers_fusioni_schede (fusione_id, perdente_id, scheda_prima)
      select v_fusione, c.id,
             to_jsonb(c)
             || jsonb_build_object(
                  '_allergeni', coalesce((select jsonb_agg(to_jsonb(a)) from public.customer_allergens a where a.customer_id = c.id), '[]'::jsonb),
                  '_consensi',  coalesce((select jsonb_agg(to_jsonb(g)) from public.gdpr_consents g where g.customer_id = c.id), '[]'::jsonb))
      from public.customers c
      where c.id = v_b;

    -- 1. prenotazioni da intestatario
    with mosse as (
      update public.reservations x set customer_id = p_superstite
      where x.customer_id = v_b
      returning x.id
    )
    insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
      select v_fusione, v_b, 'reservations', m.id::text, 'customer_id', v_b, p_superstite, 'spostata' from mosse m;

    -- 2. eventi
    with mosse as (
      update public.eventi x set cliente_id = p_superstite, updated_at = now(), updated_by = v_firma
      where x.cliente_id = v_b
      returning x.id
    )
    insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
      select v_fusione, v_b, 'eventi', m.id::text, 'cliente_id', v_b, p_superstite, 'spostata' from mosse m;

    -- 3. lapidi che puntavano a questa scheda: puntano alla superstite
    with mosse as (
      update public.customers x set merged_into = p_superstite
      where x.merged_into = v_b
      returning x.id
    )
    insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
      select v_fusione, v_b, 'customers', m.id::text, 'merged_into', v_b, p_superstite, 'spostata' from mosse m;

    -- 4. righe di prenotazione_clienti: se la superstite è già sulla
    --    stessa prenotazione, resta la riga con l'ordine più basso
    for r in select * from public.prenotazione_clienti x where x.cliente_id = v_b order by x.ordine, x.id loop
      select * into v_altra from public.prenotazione_clienti x
        where x.prenotazione_id = r.prenotazione_id and x.cliente_id = p_superstite;
      if not found then
        update public.prenotazione_clienti x set cliente_id = p_superstite where x.id = r.id;
        insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
          values (v_fusione, v_b, 'prenotazione_clienti', r.id::text, 'cliente_id', v_b, p_superstite, 'spostata');
      elsif r.ordine < v_altra.ordine then
        -- vince la riga della scheda assorbita (es. era l'intestatario)
        delete from public.prenotazione_clienti x where x.id = v_altra.id;
        insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
          values (v_fusione, v_b, 'prenotazione_clienti', v_altra.id::text, '*', 'tolta', to_jsonb(v_altra));
        update public.prenotazione_clienti x set cliente_id = p_superstite where x.id = r.id;
        insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
          values (v_fusione, v_b, 'prenotazione_clienti', r.id::text, 'cliente_id', v_b, p_superstite, 'spostata');
        if r.camera is null and v_altra.camera is not null then
          select * into v_tmp from public.prenotazione_clienti x where x.id = r.id;
          insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
            values (v_fusione, v_b, 'prenotazione_clienti', r.id::text, 'camera', 'modificata', to_jsonb(v_tmp));
          update public.prenotazione_clienti x set camera = v_altra.camera where x.id = r.id;
        end if;
      else
        -- vince la riga della superstite
        if v_altra.camera is null and r.camera is not null then
          insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
            values (v_fusione, v_b, 'prenotazione_clienti', v_altra.id::text, 'camera', 'modificata', to_jsonb(v_altra));
          update public.prenotazione_clienti x set camera = r.camera where x.id = v_altra.id;
        end if;
        delete from public.prenotazione_clienti x where x.id = r.id;
        insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
          values (v_fusione, v_b, 'prenotazione_clienti', r.id::text, '*', 'tolta', to_jsonb(r));
      end if;
    end loop;

    if v_modo = 'fusione' then

      -- 5. allergeni: stesso allergene → vince la gravità maggiore,
      --    le note si uniscono
      for r in select * from public.customer_allergens x where x.customer_id = v_b order by x.allergen_id loop
        select * into v_altra from public.customer_allergens x
          where x.customer_id = p_superstite and x.allergen_id = r.allergen_id;
        if not found then
          update public.customer_allergens x set customer_id = p_superstite where x.id = r.id;
          insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
            values (v_fusione, v_b, 'customer_allergens', r.id::text, 'customer_id', v_b, p_superstite, 'spostata');
        else
          v_rango_b := case r.severity when 'allergy' then 3 when 'intolerance' then 2 else 1 end;
          v_rango_s := case v_altra.severity when 'allergy' then 3 when 'intolerance' then 2 else 1 end;
          v_vince_b := v_rango_b > v_rango_s;
          if btrim(coalesce(r.notes, '')) <> '' and btrim(coalesce(v_altra.notes, '')) <> ''
             and btrim(r.notes) <> btrim(v_altra.notes) then
            if v_vince_b then
              v_note := btrim(r.notes) || ' · ' || btrim(v_altra.notes);
            else
              v_note := btrim(v_altra.notes) || ' · ' || btrim(r.notes);
            end if;
          elsif btrim(coalesce(r.notes, '')) <> '' then
            v_note := r.notes;
          else
            v_note := v_altra.notes;
          end if;
          if v_vince_b then
            delete from public.customer_allergens x where x.id = v_altra.id;
            insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
              values (v_fusione, v_b, 'customer_allergens', v_altra.id::text, '*', 'tolta', to_jsonb(v_altra));
            update public.customer_allergens x set customer_id = p_superstite where x.id = r.id;
            insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
              values (v_fusione, v_b, 'customer_allergens', r.id::text, 'customer_id', v_b, p_superstite, 'spostata');
            if v_note is distinct from r.notes then
              select * into v_tmp from public.customer_allergens x where x.id = r.id;
              insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
                values (v_fusione, v_b, 'customer_allergens', r.id::text, 'notes', 'modificata', to_jsonb(v_tmp));
              update public.customer_allergens x set notes = v_note where x.id = r.id;
            end if;
          else
            if v_note is distinct from v_altra.notes then
              insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
                values (v_fusione, v_b, 'customer_allergens', v_altra.id::text, 'notes', 'modificata', to_jsonb(v_altra));
              update public.customer_allergens x set notes = v_note where x.id = v_altra.id;
            end if;
            delete from public.customer_allergens x where x.id = r.id;
            insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
              values (v_fusione, v_b, 'customer_allergens', r.id::text, '*', 'tolta', to_jsonb(r));
          end if;
        end if;
      end loop;

      -- 6. consensi: stesso tipo → vince la decisione più recente
      --    (data o revoca); a pari data, quella della superstite
      for r in select * from public.gdpr_consents x where x.customer_id = v_b order by x.consent_type loop
        select * into v_altra from public.gdpr_consents x
          where x.customer_id = p_superstite and x.consent_type = r.consent_type;
        if not found then
          update public.gdpr_consents x set customer_id = p_superstite where x.id = r.id;
          insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
            values (v_fusione, v_b, 'gdpr_consents', r.id::text, 'customer_id', v_b, p_superstite, 'spostata');
        else
          v_vince_b := coalesce(greatest(r.granted_at, r.revoked_at), r.updated_at, r.created_at, '-infinity'::timestamptz)
                     > coalesce(greatest(v_altra.granted_at, v_altra.revoked_at), v_altra.updated_at, v_altra.created_at, '-infinity'::timestamptz);
          if v_vince_b then
            delete from public.gdpr_consents x where x.id = v_altra.id;
            insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
              values (v_fusione, v_b, 'gdpr_consents', v_altra.id::text, '*', 'tolta', to_jsonb(v_altra));
            update public.gdpr_consents x set customer_id = p_superstite where x.id = r.id;
            insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
              values (v_fusione, v_b, 'gdpr_consents', r.id::text, 'customer_id', v_b, p_superstite, 'spostata');
          else
            delete from public.gdpr_consents x where x.id = r.id;
            insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
              values (v_fusione, v_b, 'gdpr_consents', r.id::text, '*', 'tolta', to_jsonb(r));
          end if;
        end if;
      end loop;

      -- 7. legame con HiC
      with mosse as (
        update public.hic_clienti_legame x set customer_id = p_superstite
        where x.customer_id = v_b
        returning x.hic_customer_id
      )
      insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, valore_prima, valore_dopo, azione)
        select v_fusione, v_b, 'hic_clienti_legame', m.hic_customer_id::text, 'customer_id', v_b, p_superstite, 'spostata' from mosse m;

      -- 8. i «no»: fra schede che si stanno unendo si tolgono
      --    (decisione 5); verso altre schede si ripuntano sulla
      --    superstite, senza doppioni.
      for r in select * from public.customers_non_fusioni x where x.a_id = v_b or x.b_id = v_b loop
        v_altro := case when r.a_id = v_b then r.b_id else r.a_id end;
        delete from public.customers_non_fusioni x where x.a_id = r.a_id and x.b_id = r.b_id;
        insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
          values (v_fusione, v_b, 'customers_non_fusioni', r.a_id::text || '|' || r.b_id::text, '*', 'tolta', to_jsonb(r));
        if v_altro <> p_superstite and not (v_altro = any (p_assorbite)) then
          v_a := least(p_superstite, v_altro);
          v_bb := greatest(p_superstite, v_altro);
          if not exists (select 1 from public.customers_non_fusioni x where x.a_id = v_a and x.b_id = v_bb) then
            insert into public.customers_non_fusioni (a_id, b_id, motivo, deciso_da, deciso_da_nome, deciso_il)
              values (v_a, v_bb, r.motivo, r.deciso_da, r.deciso_da_nome, r.deciso_il)
              returning * into v_tmp;
            insert into public.customers_fusioni_legami (fusione_id, perdente_id, tabella, riga_id, campo, azione, riga_prima)
              values (v_fusione, v_b, 'customers_non_fusioni', v_a::text || '|' || v_bb::text, '*', 'creata', to_jsonb(v_tmp));
          end if;
        end if;
      end loop;

    end if;

    -- 9. la lapide
    update public.customers x
      set merged_into = p_superstite,
          merged_il = now(),
          merged_da = v_firma,
          merged_da_nome = v_nome,
          is_active = false
      where x.id = v_b;

  end loop;

  if v_modo = 'fusione' then
    -- 10. i campi scelti sulla superstite
    if p_campi is not null then
      for v_k, v_v in select e.key, e.value #>> '{}' from jsonb_each(p_campi) e loop
        if v_k in ('first_name', 'last_name') then
          v_v := btrim(v_v);
        else
          v_v := nullif(btrim(coalesce(v_v, '')), '');
        end if;
        execute format('update public.customers set %I = $1 where id = $2', v_k)
          using v_v, p_superstite;
      end loop;
    end if;

    -- 11. le spunte dei consensi sulla scheda (copia «per accesso
    --     rapido» di gdpr_consents, AllergeniEditor): per ogni tipo che
    --     ha una riga, la spunta segue la riga. Un tipo senza riga
    --     lascia la spunta com'era.
    update public.customers c
      set consenso_privacy = coalesce((select g.granted and g.revoked_at is null from public.gdpr_consents g
                                        where g.customer_id = c.id and g.consent_type = 'data_processing'), c.consenso_privacy),
          consenso_privacy_data = case when exists (select 1 from public.gdpr_consents g where g.customer_id = c.id and g.consent_type = 'data_processing')
                                       then (select case when g.granted and g.revoked_at is null then g.granted_at::timestamp end
                                               from public.gdpr_consents g where g.customer_id = c.id and g.consent_type = 'data_processing')
                                       else c.consenso_privacy_data end,
          consenso_allergie = coalesce((select g.granted and g.revoked_at is null from public.gdpr_consents g
                                         where g.customer_id = c.id and g.consent_type = 'health_data'), c.consenso_allergie),
          consenso_allergie_data = case when exists (select 1 from public.gdpr_consents g where g.customer_id = c.id and g.consent_type = 'health_data')
                                        then (select case when g.granted and g.revoked_at is null then g.granted_at::timestamp end
                                                from public.gdpr_consents g where g.customer_id = c.id and g.consent_type = 'health_data')
                                        else c.consenso_allergie_data end,
          consenso_marketing = coalesce((select g.granted and g.revoked_at is null from public.gdpr_consents g
                                          where g.customer_id = c.id and g.consent_type = 'marketing'), c.consenso_marketing),
          consenso_marketing_data = case when exists (select 1 from public.gdpr_consents g where g.customer_id = c.id and g.consent_type = 'marketing')
                                         then (select case when g.granted and g.revoked_at is null then g.granted_at::timestamp end
                                                 from public.gdpr_consents g where g.customer_id = c.id and g.consent_type = 'marketing')
                                         else c.consenso_marketing_data end
      where c.id = p_superstite;
  end if;

  -- 12. fotografia DOPO: serve ad «annulla» per sapere quali campi
  --     sono stati cambiati a mano in seguito
  update public.customers_fusioni f
    set sopravvissuto_dopo = (select to_jsonb(c) from public.customers c where c.id = p_superstite)
    where f.id = v_fusione;

  return v_fusione;
end;
$fn$;

-- PASSO 20
revoke execute on function public.clienti_fondi(uuid, uuid, uuid[], jsonb, text, text) from public, anon;

-- PASSO 21
grant execute on function public.clienti_fondi(uuid, uuid, uuid[], jsonb, text, text) to authenticated;

-- ------------------------------------------------------------
-- PASSO 22 — ELIMINA.
--   Scheda mai usata → si cancella davvero (allergeni, consensi e «no»
--   se ne vanno con lei) e resta solo «chi e quando».
--   Scheda usata → serve p_destinazione: diventa uno spostamento
--   (clienti_fondi in modo 'spostamento'), annullabile.
-- Restituisce {"esito": "eliminata"} oppure
--             {"esito": "spostata", "fusione_id": "..."}.
-- ------------------------------------------------------------
create or replace function public.cliente_elimina(p_gettone uuid, p_id uuid, p_destinazione uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_firma uuid;
  v_c record;
  v_usi text;
  v_fusione uuid;
begin
  v_firma := public.clienti_firma_modifica(p_gettone);

  select * into v_c from public.customers c where c.id = p_id for update;
  if not found then
    raise exception 'Scheda non trovata: forse è già stata eliminata.';
  end if;
  if v_c.merged_into is not null then
    raise exception 'Questa scheda è stata unita a un''altra: si annulla la fusione, non si elimina.';
  end if;

  select string_agg(
           case u.tabella
             when 'reservations' then 'prenotazioni da intestatario'
             when 'prenotazione_clienti' then 'presenze nelle prenotazioni'
             when 'eventi' then 'eventi'
             when 'hic_clienti_legame' then 'collegamento a Hotel in Cloud'
             when 'customers' then 'schede unite in questa'
             when 'customers_fusioni' then 'fusioni in cui è rimasta'
             when 'customers_fusioni_schede' then 'verbali di fusione'
             when 'customers_fusioni_legami' then 'righe di verbali di fusione'
             else u.tabella
           end || ': ' || u.righe, ', ' order by u.tabella)
    into v_usi
    from public.cliente_usi(p_id) u
    where u.conta_come_uso;

  if v_usi is null then
    insert into public.clienti_eliminazioni (eliminata_da, eliminata_da_nome, origine)
      values (v_firma, public.clienti_nome_utente(v_firma), v_c.source);
    delete from public.customers c where c.id = p_id;
    return jsonb_build_object('esito', 'eliminata');
  end if;

  if p_destinazione is null then
    raise exception 'La scheda è usata (%): scegli la scheda su cui spostare quello che contiene.', v_usi;
  end if;

  v_fusione := public.clienti_fondi(p_gettone, p_destinazione, array[p_id], null, 'spostamento', null);
  return jsonb_build_object('esito', 'spostata', 'fusione_id', v_fusione);
end;
$fn$;

-- PASSO 23
revoke execute on function public.cliente_elimina(uuid, uuid, uuid) from public, anon;

-- PASSO 24
grant execute on function public.cliente_elimina(uuid, uuid, uuid) to authenticated;

-- ------------------------------------------------------------
-- PASSO 25 — ANNULLA FUSIONE (o spostamento).
-- Le righe del verbale si riprendono dall'ultima alla prima:
--   spostata   → torna alla scheda di prima, SE punta ancora alla
--                superstite (altrimenti si salta e si conta)
--   modificata → la riga torna com'era
--   tolta      → la riga si ricrea (se nel frattempo non si può: si
--                salta e si conta)
--   creata     → la riga si toglie
-- Poi le lapidi tornano schede (attive come prima), e la superstite
-- riprende i valori di prima SOLO nei campi che nessuno ha cambiato
-- dopo la fusione. Con le catene si annulla prima l'ultima.
-- Restituisce {"riportate": n, "saltate": n}.
-- ------------------------------------------------------------
create or replace function public.fusione_annulla(p_gettone uuid, p_fusione uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_firma uuid;
  v_f record;
  v_s record;
  l record;
  v_pk text;
  v_n integer;
  v_riportate integer := 0;
  v_saltate integer := 0;
  v_cols text;
  v_k text;
  v_campi text[] := array[
    'first_name', 'last_name', 'phone', 'email', 'address', 'city',
    'province', 'zip_code', 'country', 'notes', 'note_interne',
    'category', 'preferred_language', 'preferenza_posto', 'allergie_cliente',
    'consenso_privacy', 'consenso_privacy_data', 'consenso_allergie',
    'consenso_allergie_data', 'consenso_marketing', 'consenso_marketing_data'];
  v_ora jsonb;
begin
  v_firma := public.clienti_firma_modifica(p_gettone);

  select * into v_f from public.customers_fusioni f where f.id = p_fusione for update;
  if not found then
    raise exception 'Fusione non trovata.';
  end if;
  if v_f.annullata_il is not null then
    raise exception 'Questa fusione è già stata annullata.';
  end if;

  select * into v_s from public.customers c where c.id = v_f.sopravvissuto_id for update;
  if v_s.merged_into is not null then
    raise exception 'La scheda che era rimasta è stata poi unita a un''altra: annulla prima quella fusione.';
  end if;

  perform 1 from public.customers c
    where c.id in (select s.perdente_id from public.customers_fusioni_schede s where s.fusione_id = p_fusione)
    order by c.id
    for update;

  for l in
    select * from public.customers_fusioni_legami x
    where x.fusione_id = p_fusione
    order by x.id desc
  loop
    v_pk := case l.tabella when 'hic_clienti_legame' then 'hic_customer_id' else 'id' end;

    if l.azione = 'spostata' then
      execute format('update public.%I set %I = $1 where %I::text = $2 and %I = $3',
                     l.tabella, l.campo, v_pk, l.campo)
        using l.valore_prima, l.riga_id, l.valore_dopo;
      get diagnostics v_n = row_count;
      if v_n > 0 then v_riportate := v_riportate + 1; else v_saltate := v_saltate + 1; end if;

    elsif l.azione = 'modificata' then
      select string_agg(format('%I', k), ', ') into v_cols
        from jsonb_object_keys(l.riga_prima) k
        where k <> v_pk;
      execute format('update public.%I t set (%s) = (select %s from jsonb_populate_record(null::public.%I, $1) r) where t.%I::text = $2',
                     l.tabella, v_cols,
                     (select string_agg('r.' || format('%I', k), ', ') from jsonb_object_keys(l.riga_prima) k where k <> v_pk),
                     l.tabella, v_pk)
        using l.riga_prima, l.riga_id;
      get diagnostics v_n = row_count;
      if v_n > 0 then v_riportate := v_riportate + 1; else v_saltate := v_saltate + 1; end if;

    elsif l.azione = 'tolta' then
      begin
        execute format('insert into public.%I select * from jsonb_populate_record(null::public.%I, $1)',
                       l.tabella, l.tabella)
          using l.riga_prima;
        v_riportate := v_riportate + 1;
      exception when unique_violation or foreign_key_violation or check_violation then
        v_saltate := v_saltate + 1;
      end;

    elsif l.azione = 'creata' then
      if l.tabella = 'customers_non_fusioni' then
        delete from public.customers_non_fusioni x
          where x.a_id = (l.riga_prima ->> 'a_id')::uuid
            and x.b_id = (l.riga_prima ->> 'b_id')::uuid;
        get diagnostics v_n = row_count;
        if v_n > 0 then v_riportate := v_riportate + 1; else v_saltate := v_saltate + 1; end if;
      end if;
    end if;
  end loop;

  -- le lapidi tornano schede
  update public.customers c
    set merged_into = null,
        merged_il = null,
        merged_da = null,
        merged_da_nome = null,
        is_active = coalesce((s.scheda_prima ->> 'is_active')::boolean, true)
    from public.customers_fusioni_schede s
    where s.fusione_id = p_fusione
      and c.id = s.perdente_id
      and c.merged_into = v_f.sopravvissuto_id;

  -- la superstite riprende i valori di prima nei campi non toccati dopo
  if v_f.sopravvissuto_prima is not null and v_f.sopravvissuto_dopo is not null then
    select to_jsonb(c) into v_ora from public.customers c where c.id = v_f.sopravvissuto_id;
    foreach v_k in array v_campi loop
      if (v_ora -> v_k) is not distinct from (v_f.sopravvissuto_dopo -> v_k)
         and (v_ora -> v_k) is distinct from (v_f.sopravvissuto_prima -> v_k) then
        execute format('update public.customers c set %I = (jsonb_populate_record(null::public.customers, $1)).%I where c.id = $2',
                       v_k, v_k)
          using v_f.sopravvissuto_prima, v_f.sopravvissuto_id;
      end if;
    end loop;
  end if;

  update public.customers_fusioni f
    set annullata_il = now(),
        annullata_da = v_firma,
        annullata_da_nome = public.clienti_nome_utente(v_firma)
    where f.id = p_fusione;

  return jsonb_build_object('riportate', v_riportate, 'saltate', v_saltate);
end;
$fn$;

-- PASSO 26
revoke execute on function public.fusione_annulla(uuid, uuid) from public, anon;

-- PASSO 27
grant execute on function public.fusione_annulla(uuid, uuid) to authenticated;


-- ------------------------------------------------------------
-- PASSO 28 — gli 8 pasti gift card ricevono la riga dell'intestatario
-- in prenotazione_clienti (ordine 0), come ogni altra prenotazione
-- (0.4 v77 punto 1). Solo le prenotazioni che NON hanno nessuna riga
-- (passo 0-bis). Ripetibile: la seconda volta non trova niente.
-- ------------------------------------------------------------
insert into public.prenotazione_clienti (prenotazione_id, cliente_id, ordine, creata_da_nome)
select r.id, r.customer_id, 0, 'migrazione 68'
from public.reservations r
where r.customer_id is not null
  and not exists (select 1 from public.prenotazione_clienti pc where pc.prenotazione_id = r.id);

-- PASSO 29
notify pgrst, 'reload schema';


-- =====================================================================
-- VERIFICHE (sola lettura) — una alla volta, CSV in Claude outputs
-- =====================================================================

-- ------------------------------------------------------------
-- V1 — le funzioni nuove e chi può chiamarle. Salvare: Fusione_V1.csv
-- PREVISIONE: 6 righe.
--   clienti_nome_utente, clienti_firma_modifica: definer sì,
--     authenticated no, anon no (interne);
--   cliente_usi: definer NO, authenticated sì, anon no;
--   clienti_fondi, cliente_elimina, fusione_annulla: definer sì,
--     authenticated sì, anon no.
-- ------------------------------------------------------------
select p.proname as funzione,
       case when p.prosecdef then 'sì' else 'no' end as definer,
       case when has_function_privilege('authenticated', p.oid, 'execute') then 'sì' else 'no' end as authenticated,
       case when has_function_privilege('anon', p.oid, 'execute') then 'sì' else 'no' end as anon
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('clienti_nome_utente', 'clienti_firma_modifica', 'cliente_usi',
                    'clienti_fondi', 'cliente_elimina', 'fusione_annulla')
order by 1;

-- ------------------------------------------------------------
-- V2 — il verbale e customers dopo la chiusura. Salvare: Fusione_V2.csv
-- PREVISIONE:
--   customers: select sì, insert sì, update sì, delete NO;
--   customers_fusioni, _schede, _legami, customers_non_fusioni,
--   clienti_eliminazioni: select sì, insert/update/delete NO,
--   una sola regola di accesso «…_lettura» (SELECT);
--   daily_reservations: select sì, il resto NO.
-- ------------------------------------------------------------
select t.relname as tabella,
       case when has_table_privilege('authenticated', t.oid, 'select') then 'sì' else 'no' end as lettura,
       case when has_table_privilege('authenticated', t.oid, 'insert') then 'sì' else 'no' end as inserimento,
       case when has_table_privilege('authenticated', t.oid, 'update') then 'sì' else 'no' end as modifica,
       case when has_table_privilege('authenticated', t.oid, 'delete') then 'sì' else 'no' end as cancellazione,
       (select string_agg(p.policyname || ' (' || p.cmd || ')', ', ' order by p.policyname)
          from pg_policies p where p.schemaname = 'public' and p.tablename = t.relname) as regole
from pg_class t
join pg_namespace n on n.oid = t.relnamespace
where n.nspname = 'public'
  and t.relname in ('customers', 'customers_fusioni', 'customers_fusioni_schede',
                    'customers_fusioni_legami', 'customers_non_fusioni',
                    'clienti_eliminazioni', 'daily_reservations')
order by 1;

-- ------------------------------------------------------------
-- V3 — prenotazioni ancora senza la riga dell'intestatario.
-- Salvare: Fusione_V3.csv
-- PREVISIONE: senza_nessuna_riga = 0; con_altre_righe = 0 (come al
-- passo 0-bis); righe_scritte_dalla_68 = il numero del passo 0-bis (8).
-- ------------------------------------------------------------
select
  (select count(*) from public.reservations r
    where r.customer_id is not null
      and not exists (select 1 from public.prenotazione_clienti pc where pc.prenotazione_id = r.id)) as senza_nessuna_riga,
  (select count(*) from public.reservations r
    where r.customer_id is not null
      and not exists (select 1 from public.prenotazione_clienti pc where pc.prenotazione_id = r.id and pc.cliente_id = r.customer_id)
      and exists (select 1 from public.prenotazione_clienti pc where pc.prenotazione_id = r.id)) as con_altre_righe,
  (select count(*) from public.prenotazione_clienti pc where pc.creata_da_nome = 'migrazione 68') as righe_scritte_dalla_68;

-- ------------------------------------------------------------
-- V4 — chi usa le due schede DE CRESCENZO (il caso della prova).
-- Salvare: Fusione_V4.csv
-- PREVISIONE (da F8):
--   scheda A 2cb50633…: reservations 2, prenotazione_clienti 2,
--     gdpr_consents 1 (conta_come_uso = falso);
--   scheda B b44ea4d5…: prenotazione_clienti 1, hic_clienti_legame 1,
--     gdpr_consents 1 (falso).
-- Costo: due chiamate, ciascuna 10 conteggi su indici.
-- ------------------------------------------------------------
select left(c.id::text, 8) as scheda, c.last_name, c.first_name, u.*
from public.customers c
cross join lateral public.cliente_usi(c.id) u
where c.id in ('2cb50633-005f-4e4c-a73e-3a8024df7837', 'b44ea4d5-c9f1-4dae-b530-4c39da9c57eb')
order by 1, 4;

-- ------------------------------------------------------------
-- V5 — quante schede hanno la spunta di un consenso diversa dalla riga
-- registrata in gdpr_consents (le due copie, AllergeniEditor). Serve a
-- sapere quanto vale il passo 11 di clienti_fondi, che allinea la
-- spunta alla riga quando c'è. Salvare: Fusione_V5.csv
-- PREVISIONE: 0–30 per tipo, quasi tutte «spunta sì, nessuna riga»
-- (schede vecchie).
-- Costo: una passata sulle ~865 schede, conteggi su indice.
-- ------------------------------------------------------------
select t.tipo,
       count(*) filter (where t.spunta and t.riga is null) as spunta_si_nessuna_riga,
       count(*) filter (where t.riga is not null and t.spunta is distinct from t.riga) as spunta_diversa_dalla_riga
from (
  select 'data_processing' as tipo, coalesce(c.consenso_privacy, false) as spunta,
         (select g.granted and g.revoked_at is null from public.gdpr_consents g
           where g.customer_id = c.id and g.consent_type = 'data_processing') as riga
  from public.customers c
  union all
  select 'health_data', coalesce(c.consenso_allergie, false),
         (select g.granted and g.revoked_at is null from public.gdpr_consents g
           where g.customer_id = c.id and g.consent_type = 'health_data')
  from public.customers c
  union all
  select 'marketing', coalesce(c.consenso_marketing, false),
         (select g.granted and g.revoked_at is null from public.gdpr_consents g
           where g.customer_id = c.id and g.consent_type = 'marketing')
  from public.customers c
) t
group by t.tipo
order by t.tipo;
