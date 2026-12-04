// ============================================================
// NOMI DEI CLIENTI — una copia sola (regola 31) di tre regole che
// servono in più pagine (migrazione 71, 30/11/2026):
//
//   * nomeMancante(c)   — la scheda non ha il nome (testo vuoto).
//     Il nome che non si conosce si lascia VUOTO e si mostra come
//     mancante, mai inventato (regola 61). Nel database è testo vuoto,
//     non NULL (decisione di Florestano del 30/11): la colonna resta
//     obbligatoria.
//   * tuttoMaiuscolo(s) — il testo è scritto tutto in maiuscolo
//     (almeno due lettere, nessuna minuscola).
//   * comeNome(s)       — «MARIO DE ROSSI» → «Mario De Rossi»,
//     «D'ANGELO» → «D'Angelo», «ROSSI-BIANCHI» → «Rossi-Bianchi».
//     È la proposta «Mario Rossi»: si applica solo con un tocco,
//     mai da sola.
//
// La regola che decide QUALI schede sono sospette non sta qui: sta nel
// database, funzione clienti_sospetti (migrazione 71).
// ============================================================

export var TESTO_NOME_MANCANTE = '(nome da aggiungere)'

export function nomeMancante(c) {
  if (!c) return false
  return String(c.first_name || '').trim() === ''
}

// nomeCliente(c, ordine) — il nome da MOSTRARE, una copia sola per tutte
// le pagine e le stampe (secondo commit della 71, 04/12/2026).
//   ordine 'cognome-nome' (di base) → «Rossi Mario»
//   ordine 'nome-cognome'           → «Mario Rossi»
//   nome vuoto → «Rossi (nome da aggiungere)» in tutti e due gli ordini,
//   stampe comprese (decisione di Florestano del 04/12).
// Solo per schede clienti vere: le righe finte (gift card senza cliente)
// si compongono a parte, altrimenti mostrerebbero la scritta a torto.
export function nomeCliente(c, ordine) {
  if (!c) return ''
  var cognome = String(c.last_name || '').trim()
  var nome = String(c.first_name || '').trim()
  if (nome === '') return (cognome + ' ' + TESTO_NOME_MANCANTE).trim()
  if (ordine === 'nome-cognome') return (nome + ' ' + cognome).trim()
  return (cognome + ' ' + nome).trim()
}

export function tuttoMaiuscolo(s) {
  var t = String(s || '')
  var lettere = t.replace(/[^A-Za-zÀ-ÖØ-öø-ÿ]/g, '')
  if (lettere.length < 2) return false
  return t === t.toUpperCase() && t !== t.toLowerCase()
}

export function comeNome(s) {
  var t = String(s || '').trim().replace(/\s+/g, ' ').toLowerCase()
  var fuori = ''
  var maiuscola = true
  for (var i = 0; i < t.length; i++) {
    var ch = t[i]
    if (maiuscola && ch.toUpperCase() !== ch.toLowerCase()) {
      fuori += ch.toUpperCase()
      maiuscola = false
    } else {
      fuori += ch
    }
    if (ch === ' ' || ch === '-' || ch === "'" || ch === '’') maiuscola = true
  }
  return fuori
}
