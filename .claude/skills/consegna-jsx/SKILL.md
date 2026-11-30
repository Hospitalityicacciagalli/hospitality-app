---
name: consegna-jsx
description: Consegnare file JSX/JS del progetto Hospitality 2026 — convenzioni del codice, validazione esbuild su ogni file, controllo che il file sul disco sia quello giusto, elenco dei file da committare con il messaggio di commit.
---

# Consegna JSX

1. **Rileggere il file attuale dal disco** prima di modificarlo, e annotare il fine riga
   (`git ls-files --eol <file>`).
2. **Scrivere il file completo** rispettando le convenzioni:
   `var` (mai `let`/`const`), niente funzioni freccia, niente TypeScript, niente `<select>` nativi nelle
   modali, classi Tailwind intere, niente `\u…` nel testo JSX, niente a capo letterali nei template
   string, `canEdit()` e mai `hasRole()`, PIN `type="text"`.
3. **Controllo automatico delle convenzioni** sul file scritto, con Grep:
   `\blet\b|\bconst\b`, `=>`, `<select`, `hasRole\(`, `\\u[0-9a-fA-F]{4}` nel testo JSX,
   `type="password"` vicino a PIN, classi costruite con `'…-' +`. Ogni risultato si corregge o si spiega.
4. **Validazione esbuild su ogni file consegnato**, uno per uno:
   `npx --no-install esbuild <file> --loader:.js=jsx --log-level=warning --outfile=NUL`
   (`--no-install`: non scarica mai niente). Nessun errore ammesso. Se esbuild manca
   (`node_modules` assente), fermarsi e chiedere a Florestano di lanciare `npm ci` da GitHub Desktop.
5. **Il file sul disco è quello giusto** (regola 59): rileggerlo dopo ogni scrittura, confrontarne
   l'hash (`Get-FileHash -Algorithm MD5`) con quello del contenuto preparato, controllare il fine riga,
   e guardare la differenza con `git diff --ignore-cr-at-eol --stat`.
6. **Catena di raggiungibilità** per pagine nuove (regola 36): import in `App.jsx`, rotta, voce in `Layout.jsx`.
7. **Elenco per il commit**, da dare a Florestano per GitHub Desktop:
   - ogni file **per nome**, con «nuovo» o «modificato»;
   - **la migrazione compresa** (regola 30);
   - nulla da `Claude outputs/`;
   - il **messaggio di commit** in italiano, una riga (es. «Fusione ed eliminazione dei clienti (migrazione 68)»).
   Claude non committa e non fa push.
