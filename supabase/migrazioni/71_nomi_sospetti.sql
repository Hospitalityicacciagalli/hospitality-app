-- ============================================================
-- MIGRAZIONE 71 — NOMI SOSPETTI: IL NOME SI PUÒ LASCIARE VUOTO, ELENCO E «VA BENE COSÌ»
-- 30 novembre 2026 (disegno: 0.4–0.7 v76 e 0.10 v78; letture
-- Sospetti_N1…N7 e G1…G3 del 30/11; decisioni di Florestano del 30/11)
--
-- DECISIONI SU CUI SI BASA:
--   * Il nome che non si conosce si lascia VUOTO e si mostra come
--     mancante, mai inventato (regola 61). Si salva come TESTO VUOTO,
--     non NULL (Florestano, 30/11): il programma usa la prima lettera
--     del nome e lo attacca al cognome in una ventina di punti, e con
--     NULL quattro punti della prenotazione si bloccherebbero e gli
--     altri mostrerebbero «null». L'obbligo NOT NULL della colonna
--     resta com'è: il testo vuoto lo rispetta.
--   * Un nome VUOTO non è sospetto: è lo stato onesto («nome da
--     aggiungere»). Sospetti restano i riempitivi («X», «-», un nome
--     uguale al cognome, una lettera sola) e il cognome vuoto.
--   * Il cognome resta obbligatorio, sempre.
--   * L'elenco dei sospetti lo calcola UNA funzione sola
--     (clienti_sospetti, regola 31), con gli stessi criteri della
--     lettura N7: la pagina la chiama e basta.
--   * «Va bene così» si ricorda SULLA SCHEDA STESSA (quattro colonne
--     nuove di customers), non in una tabella a parte: una tabella
--     con chiave verso customers farebbe rifiutare la fusione
--     («tabella che la fusione non conosce», migrazione 68) e
--     conterebbe come «uso» della scheda. Così si cancella con la
--     scheda e non lascia dati personali dopo un'eliminazione.
--     Vale finché nome e cognome restano quelli segnati: se cambiano,
--     la scheda torna nell'elenco da sola.
--   * Permesso nuovo «clienti_sospetti»: super_admin e direttore in
--     modifica, tutti gli altri ruoli niente. Le matrici PERSONALI
--     (Giovanni Diodato, Alessia Caserta…) NON si toccano: si
--     abilitano a mano in Utenti App, come per la 61.
--   * La fusione (clienti_fondi) accetta un nome scelto vuoto; il
--     cognome scelto vuoto resta rifiutato.
--
-- PASSI:
--   0  sola lettura, PUNTO D'ARRESTO (con la riga di stato)
--   1  customers: le quattro colonne del «va bene così»
--   2  funzione clienti_sospetti (l'elenco)
--   3  clienti_sospetti: via a public e anon
--   4  clienti_sospetti: a chi ha il login
--   5  funzione cliente_nome_ok (segna / toglie «va bene così»)
--   6  cliente_nome_ok: via a public e anon
--   7  cliente_nome_ok: a chi ha il login
--   8  permessi_ruolo: chiave clienti_sospetti ai sei ruoli
--   9  clienti_fondi: il nome scelto può essere vuoto
--   10 notify pgrst
--   V1 V2 V3 verifiche
--
-- COSA NON FA:
--   * non cambia nessun nome di nessuna scheda (le correzioni le fa la
--     sala dalla pagina, una scheda alla volta);
--   * non toglie l'obbligo NOT NULL di first_name;
--   * non tocca le matrici personali dei permessi;
--   * non tocca fusione_annulla, cliente_elimina, cliente_usi.
--
-- Si esegue UN PASSO ALLA VOLTA, in ordine. Tutto ripetibile.
-- I passi con «create or replace function» vanno copiati per intero,
-- fino a «$fn$;».
-- ⚠️ Il SQL Editor può mostrare l'avviso «destructive operations» al
-- passo 9 (per le parole delete dentro la funzione): è atteso, si va
-- avanti con «Run».
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: lo stato che la migrazione presuppone, e
--           quali passi sono già passati. UNA riga.
-- Salvare come: Migrazione_71_p0.csv
--
-- PREVISIONE (prima esecuzione):
--   nome_obbligatorio = sì
--   colonne_ok        = 0     (passo 1 non ancora eseguito)
--   f_sospetti        = no    (passo 2)
--   f_nome_ok         = no    (passo 5)
--   ruoli             = 6
--   ruoli_con_chiave  = 0     (passo 8)
--   chiavi_super_admin = 31
--   fondi_esiste      = sì
--   fondi_nuova       = no    (passo 9)
--   permesso_utente   = sì
--
-- ⛔ PUNTO D'ARRESTO: FERMARSI e scrivere a Claude se
--   * nome_obbligatorio = no, oppure ruoli ≠ 6, oppure fondi_esiste
--     o permesso_utente = no;
--   * chiavi_super_admin non è 31 (né 32 se il passo 8 è già passato).
--   Se qualche passo risulta già passato, va bene: si riparte dal
--   primo che manca.
-- ------------------------------------------------------------
select
  (select case when a.attnotnull then 'sì' else 'no' end
     from pg_attribute a
     where a.attrelid = 'public.customers'::regclass and a.attname = 'first_name') as nome_obbligatorio,
  (select count(*)
     from pg_attribute a
     where a.attrelid = 'public.customers'::regclass and not a.attisdropped
       and a.attname in ('nome_ok_come', 'nome_ok_da', 'nome_ok_da_nome', 'nome_ok_il')) as colonne_ok,
  case when to_regprocedure('public.clienti_sospetti()') is null then 'no' else 'sì' end as f_sospetti,
  case when to_regprocedure('public.cliente_nome_ok(uuid,uuid,boolean)') is null then 'no' else 'sì' end as f_nome_ok,
  (select count(*) from public.permessi_ruolo) as ruoli,
  (select count(*) from public.permessi_ruolo p where p.permessi ? 'clienti_sospetti') as ruoli_con_chiave,
  (select count(*) from public.permessi_ruolo p, jsonb_object_keys(p.permessi) k
     where p.ruolo = 'super_admin') as chiavi_super_admin,
  case when to_regprocedure('public.clienti_fondi(uuid,uuid,uuid[],jsonb,text,text)') is null
       then 'no' else 'sì' end as fondi_esiste,
  case when coalesce(pg_get_functiondef(to_regprocedure('public.clienti_fondi(uuid,uuid,uuid[],jsonb,text,text)')), '')
            like '%Il cognome non può restare vuoto%'
       then 'sì' else 'no' end as fondi_nuova,
  case when to_regprocedure('public.permesso_utente(uuid,text)') is null then 'no' else 'sì' end as permesso_utente;


-- ------------------------------------------------------------
-- PASSO 1 — customers: dove si ricorda il «va bene così».
--   nome_ok_come    : «cognome|nome» com'erano quando è stato segnato
--   nome_ok_da      : chi l'ha segnato (utente)
--   nome_ok_da_nome : il suo nome, per l'elenco
--   nome_ok_il      : quando
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
alter table public.customers
  add column if not exists nome_ok_come text,
  add column if not exists nome_ok_da uuid,
  add column if not exists nome_ok_da_nome text,
  add column if not exists nome_ok_il timestamptz;


-- ------------------------------------------------------------
-- PASSO 2 — l'elenco dei nomi sospetti. Una riga per scheda, nella
--   prima categoria che la riguarda (stessa precedenza di N7):
--     1 non è una persona > 2 cognome «Gift» > 3 solo cognome
--     > 4 particella spezzata > 5 stesso nome > 6 solo maiuscolo.
--   Escluse: le lapidi (schede unite ad altre) e le schede segnate
--   «va bene così» con nome e cognome ancora uguali a quel momento.
--   Il nome VUOTO non è sospetto (decisione del 30/11).
--   «omonimi» = chiave per raggruppare le schede della categoria 5.
--   Gira con i permessi di chi la chiama (regole di accesso di
--   customers).
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.clienti_sospetti()
returns table(
  id uuid,
  first_name text,
  last_name text,
  phone text,
  email text,
  source text,
  is_active boolean,
  created_at timestamptz,
  categoria text,
  omonimi text
)
language sql
stable
set search_path to 'public'
as $fn$
  with
  schede as (
    select cu.id, cu.first_name, cu.last_name, cu.phone, cu.email,
           cu.source, cu.is_active, cu.created_at,
           btrim(coalesce(cu.first_name, '')) as fn,
           btrim(coalesce(cu.last_name, '')) as ln
    from public.customers cu
    where cu.merged_into is null
      and (cu.nome_ok_come is null
           or cu.nome_ok_come <> coalesce(cu.last_name, '') || '|' || coalesce(cu.first_name, ''))
  ),
  tutte as (
    select btrim(coalesce(cu.first_name, '')) as fn,
           btrim(coalesce(cu.last_name, '')) as ln
    from public.customers cu
    where cu.merged_into is null
  ),
  omonimi as (
    select hic_normalizza(t.fn) || '|' || hic_normalizza(t.ln) as k
    from tutte t
    where t.fn <> ''
    group by 1
    having count(*) > 1
  ),
  classificate as (
    select s.*,
           case
             when (s.fn || ' ' || s.ln) ~* '\m(ospite|ospiti|evento|eventi|compleanno|comunione|cresima|battesimo|matrimonio|brunch|pranzo|cena|festa|laurea|srl|spa|snc|sas|tavolo|gruppo|prova|test)\M'
               then '1 non è una persona'
             when s.ln ilike 'gift %' or s.fn ilike 'beneficiario%'
               then '2 cognome «Gift»'
             when s.ln = ''
               or s.fn ~ '^[-.?_ ]+$' or s.ln ~ '^[-.?_ ]+$' or s.fn ~ ' -$' or s.ln ~ ' -$'
               or (lower(s.fn) = lower(s.ln) and s.fn <> '')
               or s.fn ~ '^[A-Za-z]\.?$' or s.ln ~ '^[A-Za-z]\.?$'
               then '3 solo cognome'
             when lower(s.fn) ~ '\m(di|de|del|della|dello|dei|la|lo|d)$'
               or lower(s.ln) ~ '^(di|de|del|della|dello|dei|la|lo|d)$'
               then '4 particella spezzata'
             when s.fn <> '' and exists (select 1 from omonimi o
                                         where o.k = hic_normalizza(s.fn) || '|' || hic_normalizza(s.ln))
               then '5 stesso nome'
             when (s.fn || s.ln) ~ '[A-Z]' and (s.fn || s.ln) !~ '[a-zàèéìòù]'
               then '6 solo maiuscolo'
           end as categoria
    from schede s
  )
  select c.id, c.first_name, c.last_name, c.phone, c.email,
         c.source, c.is_active, c.created_at, c.categoria,
         case when c.categoria = '5 stesso nome'
              then hic_normalizza(c.fn) || '|' || hic_normalizza(c.ln) end as omonimi
  from classificate c
  where c.categoria is not null
  order by c.categoria, c.ln, c.fn, c.created_at;
$fn$;


-- ------------------------------------------------------------
-- PASSO 3 — clienti_sospetti: niente a chi non ha fatto il login.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.clienti_sospetti() from public, anon;


-- ------------------------------------------------------------
-- PASSO 4 — clienti_sospetti: a chi ha fatto il login.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function public.clienti_sospetti() to authenticated;


-- ------------------------------------------------------------
-- PASSO 5 — segna (p_ok = true) o toglie (p_ok = false) il «va bene
--   così» di una scheda. Firma: chi ha il PIN aperto, altrimenti chi
--   ha fatto il login (firmatario, migrazione 60); serve il permesso
--   «Nomi sospetti» in modifica di CHI FIRMA (regola 55).
--   Si ricorda «cognome|nome» com'erano: se cambiano, non vale più.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
create or replace function public.cliente_nome_ok(p_gettone uuid, p_id uuid, p_ok boolean)
returns void
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_firma uuid;
begin
  v_firma := public.firmatario(p_gettone);
  if public.permesso_utente(v_firma, 'clienti_sospetti') <> 'write' then
    raise exception 'Serve il permesso Nomi sospetti in modifica.';
  end if;
  if p_id is null or p_ok is null then
    raise exception 'Scheda o scelta mancante.';
  end if;

  if p_ok then
    update public.customers c
      set nome_ok_come = coalesce(c.last_name, '') || '|' || coalesce(c.first_name, ''),
          nome_ok_da = v_firma,
          nome_ok_da_nome = public.clienti_nome_utente(v_firma),
          nome_ok_il = now()
      where c.id = p_id and c.merged_into is null;
  else
    update public.customers c
      set nome_ok_come = null,
          nome_ok_da = null,
          nome_ok_da_nome = null,
          nome_ok_il = null
      where c.id = p_id;
  end if;

  if not found then
    raise exception 'Scheda non trovata, o unita a un''altra: ricarica la pagina.';
  end if;
end;
$fn$;


-- ------------------------------------------------------------
-- PASSO 6 — cliente_nome_ok: niente a chi non ha fatto il login.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
revoke execute on function public.cliente_nome_ok(uuid, uuid, boolean) from public, anon;


-- ------------------------------------------------------------
-- PASSO 7 — cliente_nome_ok: a chi ha fatto il login (il permesso lo
--   controlla la funzione).
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function public.cliente_nome_ok(uuid, uuid, boolean) to authenticated;


-- ------------------------------------------------------------
-- PASSO 8 — il permesso nuovo nei permessi di base dei ruoli
--   (seconda copia di DEFAULT_PERMS_BY_ROLE in AuthContext.jsx,
--   regola 31: stesso commit). Colonne lette in N5: ruolo, permessi.
--   L'operatore || sovrascrive la chiave se c'è già: ripetibile.
-- Deve succedere: «Success. 6 rows affected» (o «No rows returned»).
-- ------------------------------------------------------------
update public.permessi_ruolo
  set permessi = permessi || jsonb_build_object('clienti_sospetti',
                   case when ruolo in ('super_admin', 'direttore') then 'write' else 'none' end);


-- ------------------------------------------------------------
-- PASSO 9 — FONDI: uguale alla migrazione 68, con DUE sole differenze:
--   * il controllo dei campi scelti rifiuta solo il COGNOME vuoto
--     (il nome vuoto è ammesso: «nome da aggiungere»);
--   * nome e cognome scelti si salvano come testo, mai NULL.
--   Copiare per intero, fino a «$fn$;». I diritti (passi 20 e 21
--   della 68) restano quelli: «create or replace» non li cambia.
-- Deve succedere: «Success. No rows returned».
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
    -- (migrazione 71) il nome può restare vuoto, il cognome no
    if p_campi ? 'last_name' and btrim(coalesce(p_campi ->> 'last_name', '')) = '' then
      raise exception 'Il cognome non può restare vuoto.';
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
          v_v := btrim(coalesce(v_v, ''));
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


-- ------------------------------------------------------------
-- PASSO 10 — l'interfaccia del database rilegge lo schema.
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- V1 — lo stato dopo: la stessa lettura del passo 0.
-- Salvare come: Migrazione_71_V1.csv
--
-- PREVISIONE: una riga.
--   nome_obbligatorio = sì, colonne_ok = 4, f_sospetti = sì,
--   f_nome_ok = sì, ruoli = 6, ruoli_con_chiave = 6,
--   chiavi_super_admin = 32, fondi_esiste = sì, fondi_nuova = sì,
--   permesso_utente = sì.
-- ------------------------------------------------------------
select
  (select case when a.attnotnull then 'sì' else 'no' end
     from pg_attribute a
     where a.attrelid = 'public.customers'::regclass and a.attname = 'first_name') as nome_obbligatorio,
  (select count(*)
     from pg_attribute a
     where a.attrelid = 'public.customers'::regclass and not a.attisdropped
       and a.attname in ('nome_ok_come', 'nome_ok_da', 'nome_ok_da_nome', 'nome_ok_il')) as colonne_ok,
  case when to_regprocedure('public.clienti_sospetti()') is null then 'no' else 'sì' end as f_sospetti,
  case when to_regprocedure('public.cliente_nome_ok(uuid,uuid,boolean)') is null then 'no' else 'sì' end as f_nome_ok,
  (select count(*) from public.permessi_ruolo) as ruoli,
  (select count(*) from public.permessi_ruolo p where p.permessi ? 'clienti_sospetti') as ruoli_con_chiave,
  (select count(*) from public.permessi_ruolo p, jsonb_object_keys(p.permessi) k
     where p.ruolo = 'super_admin') as chiavi_super_admin,
  case when to_regprocedure('public.clienti_fondi(uuid,uuid,uuid[],jsonb,text,text)') is null
       then 'no' else 'sì' end as fondi_esiste,
  case when coalesce(pg_get_functiondef(to_regprocedure('public.clienti_fondi(uuid,uuid,uuid[],jsonb,text,text)')), '')
            like '%Il cognome non può restare vuoto%'
       then 'sì' else 'no' end as fondi_nuova,
  case when to_regprocedure('public.permesso_utente(uuid,text)') is null then 'no' else 'sì' end as permesso_utente;


-- ------------------------------------------------------------
-- V2 — chi ha il permesso nuovo, ruolo per ruolo, e i diritti delle
--      due funzioni nuove.
-- Salvare come: Migrazione_71_V2.csv
--
-- PREVISIONE: 8 righe.
--   ruolo cucina, proprieta, reception, sala : none
--   ruolo direttore, super_admin             : write
--   funzione clienti_sospetti()   : anon no, authenticated sì
--   funzione cliente_nome_ok(...) : anon no, authenticated sì
-- ------------------------------------------------------------
select 'ruolo' as tipo, p.ruolo as nome, p.permessi ->> 'clienti_sospetti' as valore
from public.permessi_ruolo p
union all
select 'funzione', x.f::regprocedure::text,
       'anon ' || case when has_function_privilege('anon', x.f, 'EXECUTE') then 'sì' else 'no' end
       || ', authenticated ' || case when has_function_privilege('authenticated', x.f, 'EXECUTE') then 'sì' else 'no' end
from (values ('public.clienti_sospetti()'::regprocedure),
             ('public.cliente_nome_ok(uuid,uuid,boolean)'::regprocedure)) as x(f)
order by 1 desc, 2;


-- ------------------------------------------------------------
-- V3 — l'elenco, contato per categoria (come N7, ma con la funzione).
-- Salvare come: Migrazione_71_V3.csv
-- Costo: una lettura di customers (~870 righe), trascurabile.
--
-- PREVISIONE (N7 del 30/11: totale 658):
--   1 non è una persona    70
--   2 cognome «Gift»        4
--   3 solo cognome        da 200 a 286 (escono le schede col nome
--                         vuoto: N7 non diceva quante sono)
--   4 particella          29 o poco più (alcune schede col nome
--                         vuoto possono ricadere qui)
--   5 stesso nome         da 70 a 79 (gli omonimi col nome vuoto
--                         non contano più)
--   6 solo maiuscolo      190 o poco più
--   TOTALE                da 570 a 660
--   ⚠️ Se il totale è fuori da 570–660, scrivere a Claude prima di
--      provare la pagina.
-- ------------------------------------------------------------
select coalesce(s.categoria, 'TOTALE') as categoria,
       count(*) as schede,
       count(*) filter (where s.is_active) as attive,
       count(*) filter (where s.first_name = '') as col_nome_vuoto
from public.clienti_sospetti() s
group by grouping sets ((s.categoria), ())
order by s.categoria nulls last;
