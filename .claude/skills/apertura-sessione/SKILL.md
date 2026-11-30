---
name: apertura-sessione
description: Verifiche di apertura di ogni sessione sul progetto Hospitality 2026 — stato del repository in sola lettura, ultima migrazione, lettura del documento di contesto e controllo di cosa esiste già (regole 33 e 42) prima di proporre qualunque cosa.
---

# Apertura sessione

Niente in questa skill modifica file, il repository o il database.

1. **Stato del repository, solo lettura e senza fetch.** Eseguire:
   - `git --no-optional-locks status`
   - `git --no-optional-locks log -1 --oneline`
   - `git --no-optional-locks rev-parse HEAD origin/main`
   Mai `git fetch`, `git pull` o comandi che scrivono.
2. **Ultimo commit = `origin/main`.** Se i due hash sono diversi, o `status` mostra file modificati
   fuori da `Claude outputs/`, **fermarsi** e chiedere a Florestano da dove vengono (regola 54).
   Ricordare che `origin/main` è quello dell'ultimo fetch di GitHub Desktop: chiedere a Florestano
   di confermare che GitHub Desktop non mostra niente da scaricare.
3. **Ultima migrazione nel repository:** elencare `supabase/migrazioni/` e annotare il numero più alto.
   Confrontarlo con «Ultima migrazione eseguita» dell'ultima sezione 0 del documento: se non coincidono, dirlo.
4. **Documento di contesto** (`Claude outputs/Contesto_Progetto_Hospitality2026.md`), a pezzi:
   a. riga 1: numero di versione (deve esistere una sola copia, la più alta);
   b. REGOLA DI LETTURA PRELIMINARE e note in cima;
   c. la sezione 0 più recente, in particolare «PUNTI APERTI» e «COME SI RIPRENDE»;
   d. sezione 9 e le regole numerate pertinenti;
   e. le sezioni di riferimento del modulo che si tocca (cercarle con Grep sul titolo).
5. **Regola 33 — cosa esiste già nel codice.** Per ogni cosa che il lavoro di oggi dovrebbe «aggiungere»,
   cercare con Grep in `src/` e `supabase/` i nomi di colonne, funzioni, componenti e testi a schermo.
6. **Regola 42 — cosa esiste già nel documento.** Cercare le stesse parole chiave nel documento
   prima di scrivere «da verificare» o «da progettare».
7. **Rapporto di apertura a Florestano**, breve: versione del documento, ultimo commit, ultima
   migrazione (repo e documento), cosa è già presente (con file e riga), punti aperti che il lavoro di oggi tocca.
   Poi le domande, **tutte in un blocco solo**. Nessuna proposta di codice in questo passo.
