---
name: letture-prima-migrazione
description: Preparare il file SQL di letture (solo SELECT) da far eseguire a Florestano prima di scrivere una migrazione, con previsione e costo dichiarati prima di ogni lettura e il confronto finale previsioni contro realtà.
---

# Letture prima della migrazione

Claude non esegue niente sul database: prepara il file, Florestano lo esegue nel SQL Editor.
Modello da seguire: `esempio_letture_fusione.sql` in questa cartella.

1. **Elencare cosa serve sapere** per scrivere la migrazione: tabelle, colonne, vincoli, regole di
   accesso (`pg_policies`), trigger, corpi delle funzioni che si toccano (`pg_get_functiondef`).
2. **Creare il file** `Claude outputs/Letture_<argomento>_<AAAA-MM-GG>.sql`, con in testa come si
   eseguono (una lettura alla volta, in una query nuova, «Download CSV»). Le letture si chiamano
   con una lettera e un numero (F1, F2, … — G1 per quelle nate dopo).
3. **Per ogni lettura, scrivere PRIMA in commento:**
   - `-- Salvare come:` il nome del CSV e `-- Colonne:` quelle che il CSV deve avere;
   - `-- PREVISIONE (dichiarata prima):` cosa ci si aspetta (numeri, nomi, «0 righe»…);
   - `-- Costo:` stima (catalogo = trascurabile; tabelle grandi = quante righe, quale indice) — regola 40.
     Niente join fra insiemi grandi: si riscrivono come CTE. Se il costo non è trascurabile, dirlo a Florestano.
4. **Solo `select`.** Nessun `insert`, `update`, `delete`, `create`, nemmeno temporanei.
5. **Chi punta a una tabella si legge dal catalogo** (`pg_constraint` con `confrelid`), mai a memoria
   — regola 58. Includere anche viste e colonne «cliente» senza chiave esterna.
6. **I tipi si leggono, non si indovinano** (`information_schema.columns` / `pg_attribute`) — regola 29.
   Lo stesso per le regole di accesso della tabella sorella.
7. **Un'istruzione per lettura**, ognuna eseguibile da sola. Florestano salva ogni risultato
   come CSV in `Claude outputs` (es. `<Argomento>_F1.csv`).
8. **Confronto finale**: una tabella *Lettura | Previsione | Realtà | Esito* (✅ / ❌ / ⚠️),
   come la 0.3 del documento. Ogni ❌ spiega cosa cambia nel disegno; se cambia una decisione già
   presa, tornare da Florestano prima di scrivere la migrazione.
