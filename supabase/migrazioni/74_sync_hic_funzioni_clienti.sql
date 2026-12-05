-- ============================================================
-- MIGRAZIONE 74 — sync_hic PUO' USARE LE FUNZIONI DEGLI INDICI DI hic_clienti
-- 5 dicembre 2026
--
-- IL PROBLEMA (giro completo col gettone, verbale della migrazione 73, C2):
--   il Livello C di sync_hic.py non ha scritto nessuna scheda cliente:
--   «hic_clienti: Supabase ha risposto 403 … permission denied for
--   function hic_normalizza_telefono». Prenotazioni, pagine, addebiti,
--   pagamenti invece sono stati scritti (1089 / 421 / 1034 / 112).
--
-- PERCHE':
--   su hic_clienti c'e' un indice costruito con hic_normalizza_telefono
--   (il telefono ripulito, per trovare i doppioni). Ogni volta che si
--   scrive una scheda nuova o cambiata, il database ricalcola l'indice e
--   quindi esegue la funzione coi diritti di chi scrive. La migrazione 72
--   ha tolto queste funzioni a «tutti» e le ha date per nome solo a chi ha
--   il login e alla chiave segreta: sync_hic non c'era ancora.
--   La prova generale del passo 11 della 73 non se n'e' accorta: riscriveva
--   una scheda IDENTICA su se stessa, e in quel caso il database non
--   ricalcola gli indici. Questa volta la prova (passo 3) scrive schede
--   NUOVE, che passano per forza da tutti gli indici.
--
-- COSA FA: da' a sync_hic il permesso di ESEGUIRE le quattro funzioni di
--   pulizia di testi che possono stare negli indici (telefono, testo,
--   prefisso, email). Sono funzioni che trasformano un testo in un altro:
--   non leggono e non scrivono tabelle. Chi ha il login le puo' gia' usare.
--
-- PASSI:
--   0   sola lettura, PUNTO D'ARRESTO: quali funzioni usano gli indici
--       (e i valori di base e i vincoli) delle sei tabelle HiC
--   1   permesso di eseguire le quattro funzioni a sync_hic
--   2   notify pgrst
--   3   PROVA: nei panni di sync_hic scrive 50 schede clienti NUOVE (copie
--       delle ultime, con id negativo), poi annulla tutto.
--       DEVE finire con l'errore «PROVA_OK».
--   V1  verifica (stessa lettura del passo 0): ora tutte «sì»
--
-- COSA NON FA: non tocca tabelle, regole di accesso, altri ruoli; non
--   cambia niente per chi ha il login, per anon, per la chiave segreta.
--
-- COME SI TORNA INDIETRO: revoke execute on function … from sync_hic;
--   (con le stesse quattro funzioni del passo 1).
--
-- Tutti i passi sono ripetibili. Si esegue UN PASSO ALLA VOLTA, in ordine.
-- ============================================================


-- ------------------------------------------------------------
-- PASSO 0 — sola lettura: le funzioni «nascoste» delle tabelle HiC
-- Salvare come: Migrazione_74_p0.csv
-- Colonne: tabella, usata_da, funzione, coi_diritti_di, sync_hic_puo_eseguire
--
-- DEVE SUCCEDERE: da 1 a 4 righe, tutte di hic_clienti (forse qualcuna di
--   altre tabelle HiC), usata_da «indice …». Fra le funzioni c'e'
--   hic_normalizza_telefono(text) con sync_hic_puo_eseguire = «NO».
--   Le funzioni sono solo fra queste quattro: hic_normalizza_telefono,
--   hic_normalizza, hic_prefisso, hic_email_alias.
-- ⛔ PUNTO D'ARRESTO: se compare una funzione DIVERSA da quelle quattro,
--   oppure coi_diritti_di = «proprietario (definer)», FERMARSI e mandare
--   il CSV a Claude. Se le righe sono 0, fermarsi lo stesso.
-- ------------------------------------------------------------
with tabelle as (
  select c.oid, c.relname
  from pg_class c
  where c.relnamespace = 'public'::regnamespace
    and c.relname in ('hic_prenotazioni','hic_addebiti','hic_pagamenti',
                      'hic_clienti','hic_sync_log','hic_categorie_addebito')
),
oggetti as (
  select t.relname as tabella, 'indice ' || i.indexrelid::regclass::text as usata_da,
         'pg_class'::regclass as classe, i.indexrelid as oggetto
  from pg_index i join tabelle t on t.oid = i.indrelid
  union all
  select t.relname, 'valore di base della colonna ' || a.attname,
         'pg_attrdef'::regclass, d.oid
  from pg_attrdef d
  join tabelle t on t.oid = d.adrelid
  join pg_attribute a on a.attrelid = d.adrelid and a.attnum = d.adnum
  union all
  select t.relname, 'vincolo ' || k.conname, 'pg_constraint'::regclass, k.oid
  from pg_constraint k join tabelle t on t.oid = k.conrelid
)
select o.tabella,
       o.usata_da,
       p.oid::regprocedure::text as funzione,
       case when p.prosecdef then 'proprietario (definer)' else 'chi chiama (invoker)' end as coi_diritti_di,
       case when has_function_privilege('sync_hic', p.oid, 'execute') then 'sì' else 'NO' end as sync_hic_puo_eseguire
from oggetti o
join pg_depend dp on dp.classid = o.classe and dp.objid = o.oggetto
                 and dp.refclassid = 'pg_proc'::regclass
join pg_proc p on p.oid = dp.refobjid
where p.pronamespace = 'public'::regnamespace
order by o.tabella, o.usata_da, funzione;


-- ------------------------------------------------------------
-- PASSO 1 — sync_hic puo' eseguire le quattro funzioni di pulizia
-- (anche quelle che oggi non stanno in un indice: una puo' chiamare
--  l'altra, e il permesso serve anche per la chiamata «di seconda mano»)
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
grant execute on function
  public.hic_normalizza_telefono(text),
  public.hic_normalizza(text),
  public.hic_prefisso(text),
  public.hic_email_alias(text)
to sync_hic;


-- ------------------------------------------------------------
-- PASSO 2 — l'API rilegge i permessi
-- Deve succedere: «Success. No rows returned».
-- ------------------------------------------------------------
notify pgrst, 'reload schema';


-- ------------------------------------------------------------
-- PASSO 3 — PROVA: schede clienti NUOVE scritte da sync_hic, poi annullate
-- Copia le ultime 50 schede che hanno telefono o email, con id negativo
-- (-1 … -50, che in HiC non esistono), e le scrive nei panni di sync_hic.
-- Poi rifiuta tutto con un errore voluto: NIENTE resta salvato.
--
-- DEVE SUCCEDERE: un errore rosso che comincia con
--   «PROVA_OK — sync_hic scrive schede clienti nuove; niente e' stato salvato (schede provate: 50)»
--   (il numero puo' essere piu' basso se le schede con telefono o email
--   sono meno di 50, ma non 0).
-- ⛔ Se il messaggio e' un altro (per esempio «permission denied for
--   function …», o PROVA_FALLITA, o PROVA_INCERTA): FERMARSI e mandarlo a
--   Claude. Niente e' stato salvato in nessun caso.
-- ------------------------------------------------------------
do $$
declare
  v_n integer;
begin
  set local role sync_hic;

  insert into public.hic_clienti
  select (jsonb_populate_record(null::public.hic_clienti,
            jsonb_set(to_jsonb(c), '{id}', to_jsonb(-s.n)))).*
  from (
    select c0.*, row_number() over (order by c0.id desc) as n
    from public.hic_clienti c0
    where to_jsonb(c0) ->> 'telefono' is not null
       or to_jsonb(c0) ->> 'email' is not null
    order by c0.id desc
    limit 50
  ) s
  join public.hic_clienti c on c.id = s.id;

  get diagnostics v_n = row_count;
  if v_n = 0 then
    raise exception 'PROVA_FALLITA: nessuna scheda con telefono o email da copiare';
  end if;

  raise exception 'PROVA_OK — sync_hic scrive schede clienti nuove; niente e'' stato salvato (schede provate: %)', v_n;
exception
  when unique_violation then
    raise exception 'PROVA_INCERTA: una copia si scontra con un altro vincolo di unicita'' (%). Niente salvato: scrivere a Claude.', sqlerrm;
end
$$;


-- ------------------------------------------------------------
-- V1 — verifica: la stessa lettura del passo 0
-- Salvare come: Migrazione_74_v1.csv
-- DEVE SUCCEDERE: le stesse righe del passo 0, ma ora tutte con
--   sync_hic_puo_eseguire = «sì».
-- ------------------------------------------------------------
with tabelle as (
  select c.oid, c.relname
  from pg_class c
  where c.relnamespace = 'public'::regnamespace
    and c.relname in ('hic_prenotazioni','hic_addebiti','hic_pagamenti',
                      'hic_clienti','hic_sync_log','hic_categorie_addebito')
),
oggetti as (
  select t.relname as tabella, 'indice ' || i.indexrelid::regclass::text as usata_da,
         'pg_class'::regclass as classe, i.indexrelid as oggetto
  from pg_index i join tabelle t on t.oid = i.indrelid
  union all
  select t.relname, 'valore di base della colonna ' || a.attname,
         'pg_attrdef'::regclass, d.oid
  from pg_attrdef d
  join tabelle t on t.oid = d.adrelid
  join pg_attribute a on a.attrelid = d.adrelid and a.attnum = d.adnum
  union all
  select t.relname, 'vincolo ' || k.conname, 'pg_constraint'::regclass, k.oid
  from pg_constraint k join tabelle t on t.oid = k.conrelid
)
select o.tabella,
       o.usata_da,
       p.oid::regprocedure::text as funzione,
       case when p.prosecdef then 'proprietario (definer)' else 'chi chiama (invoker)' end as coi_diritti_di,
       case when has_function_privilege('sync_hic', p.oid, 'execute') then 'sì' else 'NO' end as sync_hic_puo_eseguire
from oggetti o
join pg_depend dp on dp.classid = o.classe and dp.objid = o.oggetto
                 and dp.refclassid = 'pg_proc'::regclass
join pg_proc p on p.oid = dp.refobjid
where p.pronamespace = 'public'::regnamespace
order by o.tabella, o.usata_da, funzione;
