---
name: chiusura-sessione
description: Chiudere una sessione del progetto Hospitality 2026 — verbale di prova in PDF da stampare e documento di contesto portato alla versione successiva, modificato riga per riga contando le righe prima e dopo.
---

# Chiusura sessione

1. **Verbale di prova** `Claude outputs/Verbale_<Argomento>.pdf`. Il modello è
   `esempio_Verbale_Fusione_Clienti.pdf` in questa cartella; il punto di partenza per il programma
   Python è `genera_verbale_esempio.py`, da copiare e adattare (lanciato con `py`, reportlab):
   - in testa: Data, Dispositivo, Sigla versione, Provato da; e chi deve firmare col PIN;
   - parte 0: se il commit è ancora da fare, prima il passo «Commit (GitHub Desktop)»,
     con i file elencati per nome, la migrazione compresa, e il messaggio;
   - **primo passo della prova: «Controlla la riga Versione in fondo al menu»**
     (la sigla deve essere quella del commit; se dopo 10 minuti è ancora vecchia, STOP; regola 49);
   - poi parti A, B, …; per ogni passo: casella, **Fai**, **Deve succedere**, l'eventuale **STOP**,
     **Esito: □ OK □ diverso → ____**;
   - i passi da fare con un'altra persona (Direttore, postazione condivisa) segnati come tali.
   Verificare che il PDF esista sul disco e si apra.
2. **Documento di contesto alla versione successiva**, solo dopo le risposte di Florestano sul verbale
   o su sua indicazione:
   a. **contare le righe** del documento prima di toccarlo e annotare il numero;
   b. **modificare riga per riga** (regola 26): leggere ogni riga da cambiare prima di cambiarla;
      mai sostituzioni «da questo testo a quello», perché il documento ripete apposta le stesse frasi;
   c. riga 1: `=== VERSIONE NN+1 — ULTIMA VALIDA — <data> ===`;
   d. **nota nuova in cima** (`> **Nota vNN+1:** …`), dopo l'ultima nota, che dica: cosa è fatto,
      migrazione eseguita/committata/provata separatamente (regola 30), ultima migrazione eseguita, prossimo passo;
   e. **sezione 0 nuova** prima della precedente, con le sottosezioni abituali: verifiche di apertura,
      regole 33/42, letture contro previsioni, decisioni di Florestano, cosa c'è in produzione,
      come è stata provata, note di lavoro, punti aperti, come si riprende;
   f. eventuale regola nuova in coda alle regole numerate, col numero successivo;
   g. **contare di nuovo le righe**: la differenza deve essere quella attesa; se no, fermarsi.
3. **Una sola copia** del documento: la versione vecchia non resta accanto a quella nuova.
4. **Riepilogo finale a Florestano:** file da committare (se restano), verbale da stampare,
   versione del documento, punti aperti.
