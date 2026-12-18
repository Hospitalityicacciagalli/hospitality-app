# Hospitality 2026 — I Cacciagalli — istruzioni per Claude

## Chi sono e come lavoriamo
- Sono **Florestano**, non sono un programmatore.
- **File sempre completi**, mai frammenti, patch o «sostituisci la riga 40».
- **Prima le decisioni a parole**, poi il codice: per ogni scelta dimmi cosa cambia in pratica
  (cosa vedrà la sala, cosa succede ai dati, cosa non si potrà più fare).
- **Tutte le domande in un blocco solo**, numerate, alla fine del messaggio.
- **Guida passo per passo**: un passo alla volta, con cosa devo vedere se è andato bene.
- Ascolta le mie obiezioni sull'architettura: spesso vedo cose che il codice non dice.
- Uno scenario operativo («siccome in reception…») non è un fatto finché non l'ho confermato io (regola 43).
- **Sessioni brevi**: restare intorno al 50% del contesto, massimo 60%, salvo quando è indispensabile andare oltre.
  Avvicinandosi al limite: proporre di chiudere, lasciare gli appunti in `Claude outputs`, ripartire in una sessione nuova.

## Documento di contesto
- Sta in `Claude outputs/Contesto_Progetto_Hospitality2026.md` (cartella NON committata).
  Vale solo la copia con la riga `=== VERSIONE NN — ULTIMA VALIDA ===` più alta.
- È lunghissimo (~770 KB, righe molto lunghe): **si legge a pezzi**, mai intero.
  1. righe 1–95: REGOLA DI LETTURA PRELIMINARE e note in cima (v41→ultima);
  2. la sezione `## 0. Novità della vNN` più recente (la prima che si trova);
  3. `## 9. Principi tecnici critici`;
  4. le regole numerate: cercare le righe che iniziano con `23.` … `61.` (la 55 è nella sez. 0.6 v61);
  5. le sezioni di riferimento del modulo toccato (17 HiC, 4-decies cassa, 5 stipendi…).
- Prima di dire «da verificare» o «manca», cercare la parola chiave nel documento (regola 42).
- I due documenti Eventi (`Evento_Descrizione_Generale.md`, `Eventi_Piano_Sviluppo_Modulo.md`)
  vanno riletti prima di toccare prenotazioni, coperti, cassa o eventi.

## Convenzioni del codice (JSX)
- `var`, **mai** `let`/`const`. **Niente funzioni freccia**: `function () { … }`.
- **Niente TypeScript.**
- **Mai `<select>` nativi nelle finestre modali** (iPad): liste di pulsanti tappabili.
- **Classi Tailwind sempre intere**, mai costruite a pezzi (`'bg-' + colore` è vietato): classi intere o tabella di scelta.
- **Niente escape `\u…` nel testo JSX**: si scrive il carattere vero.
- Niente a capo letterali nei template string: `\n`.
- Trabocchetto ASI: una riga che inizia con `(` dopo `var x = {}` va separata.
- Permessi: **`canEdit('feature')`**, **mai `hasRole()`** (ignora l'elevazione PIN, regola 35).
  `FEATURES` è la fonte unica.
- Campi PIN: `type="text"` mascherato via CSS, mai `type="password"` (regola 38).
- **Fine riga come l'originale**, file per file: controllare con `git ls-files --eol <file>`
  (oggi i JSX sono CRLF sul disco, le migrazioni LF). Differenze con `git diff --ignore-cr-at-eol`.
- **Validazione esbuild su ogni file JSX/JS prima di ogni consegna** (esbuild 0.21.5, installato con `npm ci`):
  `npx --no-install esbuild <file> --loader:.js=jsx --log-level=warning --outfile=NUL`.
- Permessi/menu/rotte: `AuthContext.jsx` + `App.jsx` + `Layout.jsx` nello stesso commit.

## Plugin ponytail (installato il 18/12/2026) — vale meno di questo file
- Ponytail («scrivi il minimo che funziona») è attivo in ogni sessione. Le sue regole valgono
  **solo dove non contraddicono questo file**: in caso di conflitto vince sempre il CLAUDE.md.
- «Modifica più corta» riguarda il codice scritto, **non la consegna**: i file a Florestano restano
  sempre completi, con la sequenza di lavoro, le migrazioni a passi ripetibili, il passo 0 e le verifiche V.
- **Niente file di test** né controlli automatici nuovi aggiunti di iniziativa: il progetto non ha una
  suite di test. Le prove restano il verbale di prova e le verifiche V delle migrazioni.
- Non togliere controlli, permessi (`canEdit`), verifiche o passi di sicurezza per accorciare il codice.

## Convenzioni SQL (migrazioni)
- File in `supabase/migrazioni/NN_nome.sql`. Il **numero si assegna quando si scrive il file**,
  mai prenotato prima (regola 25; il 38 è bruciato).
- **Un'istruzione per passo**: il SQL Editor esegue ogni istruzione in una transazione sua,
  e incollare il file intero dà «Failed to fetch».
- **Ogni passo ripetibile** a vuoto (`if not exists`, `on conflict do nothing`, `create or replace`…):
  se un passo fallisce, i precedenti sono già passati (regola 23).
- **Niente tabelle temporanee** (regola 23): i valori stanno dentro l'istruzione che li usa.
- Passo 0 di sola lettura con punto d'arresto; verifiche V con previsione dichiarata.
- **Ultimo passo: `notify pgrst, 'reload schema';`**.
- pgcrypto: `set search_path = public, extensions`.

## La sequenza di lavoro (sempre questa)
1. **Decisioni**: proposta a parole con conseguenze pratiche → mie risposte.
2. **Letture con previsioni**: file SQL in `Claude outputs`, previsione e costo scritti prima (regole 40, 58, 29).
3. **Migrazione**: la scrive Claude, **la eseguo io** nel SQL Editor, un passo alla volta, col foglio da spuntare.
4. **Pagine**: JSX completi, validati, verificati sul disco.
5. **Commit**: **lo faccio io con GitHub Desktop**; Claude mi dà l'elenco dei file (migrazione compresa, per nome) e il messaggio.
6. **Verbale di prova** stampabile (PDF), primo passo della prova «controlla la riga Versione in fondo al menu».
7. **Documento di contesto vN+1**.
I PDF (fogli di esecuzione e verbali) si fanno con Python e reportlab (`py`, reportlab installato per l'utente).
Skill di riferimento: `apertura-sessione`, `letture-prima-migrazione`, `migrazione`,
`consegna-jsx`, `chiusura-sessione` (in `.claude/skills/`).

## Regole numerate più importanti (testo pieno nel documento)
- **23** — Niente tabelle temporanee; ogni istruzione ripetibile per conto suo.
- **25** — Il numero di migrazione si assegna quando si scrive il file; si esegue un'istruzione alla volta.
- **26** — Il documento si modifica riga per riga, contando le righe prima e dopo.
- **29** — Il tipo di una chiave esterna si legge dal catalogo, non si indovina.
- **30** — Migrazione eseguita, file committato, funzione provata: tre consegne diverse.
- **31** — Un calcolo in due copie diverge: contare le copie con grep e ridurle a una.
- **32 / 43** — Lo stato operativo e il modo di lavorare non si deducono dai dati: si chiedono.
- **33** — Prima di progettare una cosa «che manca», verificare che non esista già.
- **34** — Due campi che sembrano doppioni possono essere complementari.
- **35** — Un permesso concesso non è un permesso che funziona: cercare chi protegge il pulsante.
- **36** — Un file nel repository non è in produzione se manca import, rotta o voce di menu.
- **38** — Il PIN è una firma: mai `type="password"`.
- **40** — Una query di misura è un intervento in produzione: il costo si stima prima.
- **42** — Prima di scrivere «da verificare», cercare nel documento.
- **46 / 48** — Decidere dove finisce un dato che si vede, e come si toglie.
- **49** — Prima di dichiarare fallita una prova, ricaricare (riga Versione in fondo al menu).
- **55** — L'elevazione PIN vive nel browser: le scritture passano dal gettone del database.
- **58** — Chi cancella chiede al catalogo chi gli punta contro.
- **59** — Un file dichiarato scritto non è scritto: rileggerlo dal disco e confrontarlo.
- **60** — Un archivio che nessuno legge più si chiude in scrittura la sera stessa.
- **61** — Un dato che non si conosce si lascia vuoto e si mostra come mancante, mai inventato.
- **62** — Una pagina congelata si toglie dalle verifiche solo dopo un controllo dei suoi legami:
  tabelle che legge e su cui scrive; le tabelle solo sue si ignorano; per le tabelle condivise
  **su cui scrive** una lettura nel database conta le righe lasciate e la data dell'ultima.
  Se sono zero, o vecchie e di prova, la pagina esce dalle verifiche future (annotato con la data del controllo).

## Pagine congelate o non in uso (regola 62) — escluse da verifiche e lavori trasversali
- **Sale e Tavoli** — `src/pages/SalePage.jsx`, rotta `/sale`, menu solo super_admin. Congelata dalla v40
  (troppo articolata per la sala). Tabelle solo sue: `tavoli`, `layout_sala`, `layout_base`,
  `layout_base_tavoli`, `ostacoli_sala`, `tavoli_uniti`, `etichette_servizio`. Legge `sale`, `customers`,
  `reservations`. Nel codice prova a scrivere su `tavoli_prenotazioni` (condivisa con ReservationDay) con id
  di `tavoli`, ma la chiave esterna `tavolo_id` → `tavoli_sala` lo rifiuta: **letture del 04/12/2026**
  (`Claude outputs/Letture_SalePage_2026-12-04.sql`, CSV `SalePage_S1`–`S4`): 0 righe della pagina vecchia
  su 11 totali. Esclusa dalle verifiche dal 04/12/2026.
- **Cassa vecchia** — `src/pages/CassaPage.jsx`, rotta `/cassa-old`, sola consultazione.
- **Gestione sale (vecchia)** — `src/pages/GestioneSalePage.jsx`: **non in uso**, nessun import, rotta o voce
  di menu; si tiene, non si cancella. **Controllo a ogni apertura**: `git grep -n GestioneSalePage -- src`
  deve trovare solo il file stesso. Se qualcuno la importa, fermarsi e chiedere.

## Divieti assoluti
- **Nessun accesso al database di produzione**: Claude scrive i file SQL, li esegue Florestano.
- **Nessun commit, nessun push**, nessun cambio di branch: li fa Florestano con GitHub Desktop.
- **Nessun `git fetch`/`pull`** nelle verifiche: solo comandi di lettura con `--no-optional-locks`.
- Nessuna modifica al codice in una sessione dichiarata «solo letture» o «solo decisioni».
- Niente `npm audit fix` né altri comandi che cambiano `package.json` / `package-lock.json` senza una decisione apposita.
- Se in GitHub Desktop ci sono modifiche che non vengono da questa sessione: chiedere prima di toccare qualunque file (regola 54).

## Dove stanno le cose
- Copia di lavoro unica: `C:\PROGETTI\hospitality-app` (regola 54).
- Migrazioni: `supabase/migrazioni/` (nel repository dalla 60 in poi).
- Edge Function: `supabase/functions/`; una modifica si ridistribuisce a mano da Supabase prima del commit del JSX.
- Lavori di Claude non da committare (letture, CSV, PDF, appunti): `Claude outputs/`.
- Modelli da copiare, nelle cartelle delle skill: `.claude/skills/migrazione/esempio_Esecuzione_Migrazione_68.pdf`
  e `genera_foglio_esempio.py` (foglio di esecuzione), `.claude/skills/chiusura-sessione/esempio_Verbale_Fusione_Clienti.pdf`
  e `genera_verbale_esempio.py` (verbale di prova), `.claude/skills/letture-prima-migrazione/esempio_letture_fusione.sql` (letture).
