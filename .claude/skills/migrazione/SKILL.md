---
name: migrazione
description: Scrivere una migrazione Supabase del progetto Hospitality 2026 — file numerato con passo 0 di sola lettura e punti d'arresto, passi ripetibili, verifiche V con previsioni, prova su Postgres finto e foglio PDF da spuntare per l'esecuzione.
---

# Migrazione

Claude scrive il file; **Florestano lo esegue** nel SQL Editor, un passo alla volta.
Prima: le letture (skill `letture-prima-migrazione`) e le decisioni di Florestano.

1. **Numero:** il più alto in `supabase/migrazioni/` + 1, assegnato **adesso** (regola 25).
   File: `supabase/migrazioni/NN_nome_breve.sql`, fine riga come le altre migrazioni (`git ls-files --eol`).
2. **Intestazione in commento:** prima riga `MIGRAZIONE NN — <TITOLO>`; poi cosa fa, decisioni su cui
   si basa, elenco dei passi, cosa NON fa.
3. **Passo 0 — sola lettura**, con **punto d'arresto** dichiarato: «se il risultato non è X, fermarsi
   e avvisare Claude». Legge lo stato che la migrazione presuppone (chi punta contro, regola 58).
   Aggiungere una **lettura di stato** che dica in una riga quali passi sono già passati (regola 25).
4. **Passi numerati, una istruzione ciascuno**, ogni passo **ripetibile** (regola 23):
   `if not exists`, `create or replace`, `on conflict do nothing`, `update` che non trova la vecchia chiave.
   **Niente tabelle temporanee.** Tipi letti dal catalogo (regola 29). Regole di accesso confrontate
   con la tabella sorella dentro la migrazione stessa.
5. Se si chiude in scrittura qualcosa che nessuno legge più, farlo **nella stessa migrazione** (regola 60).
6. **Ultimo passo operativo:** `notify pgrst, 'reload schema';`.
7. **Verifiche V1, V2, …** solo lettura, ognuna con **previsione scritta prima** del risultato.
8. **Prova su Postgres finto quando possibile:** copiare colonne, vincoli e regole di accesso dalle
   letture; eseguire tutto, poi **una seconda volta** (deve passare a vuoto), poi i casi di rifiuto.
   Dire chiaramente cosa la prova non ha potuto coprire.
9. **Foglio PDF da stampare** `Claude outputs/Esecuzione_Migrazione_NN.pdf`. Il modello è
   `esempio_Esecuzione_Migrazione_68.pdf` in questa cartella; il punto di partenza per il programma
   Python è `genera_foglio_esempio.py`, da copiare e adattare (lanciato con `py`, reportlab):
   - in testa: Data, Ora inizio, Ora fine, Eseguita da;
   - «Prima di cominciare», con le spunte: file giusto (percorso e prima riga), Supabase sul progetto
     giusto con la pagina ricaricata, nessuno che usa la parte toccata;
   - come si fa ogni passo: «New query» → incolla solo quel passo → Run → guarda → spunta;
     se un passo dà errore: fermarsi, copiare il messaggio, scriverlo a Claude;
   - per ogni passo: casella, titolo, **Copia: da «…» fino a «…»**, **Deve succedere**, l'eventuale
     **Salva il risultato come …csv**, l'eventuale **STOP — FERMATI e scrivimi se …**,
     e **Esito: □ come previsto □ diverso → ____**.
10. **Verificare sul disco** il file `.sql` e il PDF (regola 59) e dire a Florestano che la migrazione
    va committata **per nome** insieme ai JSX (regola 30).
