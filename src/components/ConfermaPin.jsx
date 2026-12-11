import { useState, useEffect } from 'react'
import { supabase } from '../lib/supabase'

// ============================================================
// DUE BLOCCHI ANTI-TENTATIVI, con due mestieri diversi
//
// 1) DATABASE (migrazione 59-60, funzione pin_controlla): 5 PIN
//    sbagliati sullo STESSO nome bloccano quella persona per 15
//    minuti, su tutte le postazioni. E' il blocco vero: non si azzera
//    cambiando browser. Quando scatta, il database risponde con
//    "PIN bloccato per troppi tentativi errati: riprova tra N minuti."
//
// 2) DISPOSITIVO (qui, localStorage): 7 errori su QUALUNQUE nome
//    bloccano questa finestra per 3 minuti. E' solo un freno contro chi
//    prova nomi diversi uno dopo l'altro (4 tentativi a testa non
//    farebbero mai scattare il blocco del database).
//
// Per questo la finestra NON mostra piu' "Tentativi rimasti: N": il
// numero del dispositivo (7) e quello del database (5, per persona)
// non coincidono, e il messaggio diceva "ne restano 2" proprio mentre
// il database aveva appena bloccato quella persona.
// ============================================================
var MAX_FAILS = 7
var LOCK_MINUTES = 3

// ============================================================
// PERCHE' IL CAMPO PIN NON E' type="password"
//
// Chrome (e ogni gestore di password) propone di salvare le
// credenziali quando un <form> che contiene un campo type="password"
// viene inviato con successo. Non ha modo di distinguere una
// credenziale di accesso da una FIRMA PERSONALE: per lui sono la
// stessa cosa. autocomplete="off" su quel campo viene ignorato
// deliberatamente proprio in questo scenario.
//
// ⚠️ Un PIN salvato nel browser e' un PIN che si autocompila da solo
// su un dispositivo CONDIVISO: chiunque apra la modale firmerebbe a
// nome di chi lo ha salvato. Sarebbe la fine della tracciabilita' su
// cui poggiano cassa, chiusure firmate ed elevazione dei permessi.
//
// Soluzione: campo type="text" — che il gestore password NON riconosce
// come credenziale — mascherato via CSS con -webkit-text-security.
// Le cifre restano nascoste esattamente come prima: cambia solo COME
// sono nascoste. Su iPad il tastierino numerico continua a uscire
// grazie a inputMode="numeric".
// Gli attributi data-lpignore / data-1p-ignore / data-form-type dicono
// la stessa cosa a LastPass, 1Password e simili.
// ============================================================
var MASCHERA_PIN = { WebkitTextSecurity: 'disc' }

function nowMs() { return Date.now() }

export default function ConfermaPin(props) {
  // props attese:
  //   open        (bool)        se mostrare la modale
  //   title       (string)      titolo opzionale
  //   message     (string)      testo opzionale
  //   soloFirma   (bool)        true = il PIN firma UNA operazione e la
  //                             postazione resta com'era. Senza: alza la
  //                             postazione («Entra con PIN», Estendi,
  //                             prenotazioni, variabili cassa).
  //   onCancel    (function)    chiamata su Annulla / chiusura
  //   onConfirmed (function)    chiamata con
  //                             { user_id, nome, role, permissions, gettone, scadenza }
  //                             su PIN valido per l'utente scelto.
  //
  // Il PIN si verifica nel database, che rilascia SEMPRE un gettone
  // valido solo per questa postazione e solo per pochi minuti:
  //   soloFirma -> apri_firma (migrazione 75): dice CHI ha firmato e non
  //                alza niente. Chi non ne ha bisogno (es. chiusura di
  //                cassa) lo ignora: scade da solo.
  //   senza     -> apri_elevazione: la pagina lo passa ad
  //                AuthContext.attivaElevazione, che lo tiene.
  // ⚠️ Una finestra che chiede solo una firma DEVE dire soloFirma: senza,
  // il database considera la postazione alzata e nessuna fascia lo dice.

  var [utenti, setUtenti] = useState([])
  var [loadingList, setLoadingList] = useState(false)
  var [selectedUserId, setSelectedUserId] = useState('')

  var [pin, setPin] = useState('')
  var [loading, setLoading] = useState(false)
  var [error, setError] = useState(null)
  var [lockUntil, setLockUntil] = useState(0)
  var [, setTick] = useState(0)

  // All'apertura: azzera i campi, rilegge il blocco salvato, carica i nick.
  useEffect(function() {
    if (props.open) {
      setPin('')
      setSelectedUserId('')
      setError(null)
      var stored = parseInt(localStorage.getItem('icg_pin_lock_until') || '0', 10)
      setLockUntil(isNaN(stored) ? 0 : stored)
      caricaUtenti()
    }
  }, [props.open])

  // Aggiorna il conto alla rovescia mentre il blocco e' attivo.
  useEffect(function() {
    if (lockUntil > nowMs()) {
      var iv = setInterval(function() { setTick(function(t) { return t + 1 }) }, 1000)
      return function() { clearInterval(iv) }
    }
  }, [lockUntil])

  function caricaUtenti() {
    setLoadingList(true)
    supabase.rpc('lista_utenti_pin').then(function(result) {
      setLoadingList(false)
      if (result.error) {
        setError('Errore nel caricamento degli utenti: ' + result.error.message)
        setUtenti([])
        return
      }
      var rows = result.data || []
      setUtenti(rows)
      // Se c'e' un solo utente con PIN, lo preseleziono per comodita'.
      if (rows.length === 1) setSelectedUserId(rows[0].id)
    })
  }

  function getFails() {
    var f = parseInt(localStorage.getItem('icg_pin_fail_count') || '0', 10)
    return isNaN(f) ? 0 : f
  }

  function clearLock() {
    localStorage.setItem('icg_pin_fail_count', '0')
    localStorage.removeItem('icg_pin_lock_until')
    setLockUntil(0)
  }

  function isLocked() { return lockUntil > nowMs() }

  function tempoRimasto() {
    var ms = lockUntil - nowMs()
    if (ms < 0) ms = 0
    var s = Math.ceil(ms / 1000)
    var m = Math.floor(s / 60)
    var sec = s % 60
    return (m > 0 ? m + ' min ' : '') + sec + ' s'
  }

  function selezionaUtente(uId) {
    if (isLocked() || loading) return
    setSelectedUserId(uId)
    setError(null)
  }

  function handleVerify(e) {
    if (e) e.preventDefault()
    setError(null)
    if (isLocked()) return
    if (!selectedUserId) {
      setError('Tocca il tuo nome nell\'elenco.')
      return
    }
    if (!/^[0-9]{6}$/.test(pin)) {
      setError('Inserisci il PIN a 6 cifre.')
      return
    }
    setLoading(true)
    var funzione = props.soloFirma ? 'apri_firma' : 'apri_elevazione'
    supabase.rpc(funzione, { p_user_id: selectedUserId, p_pin: pin }).then(function(result) {
      setLoading(false)
      if (result.error) {
        var msg = result.error.message || ''
        setPin('')
        // Il blocco del database e' un messaggio per la persona, non un
        // errore tecnico: si mostra cosi' com'e'.
        if (msg.indexOf('PIN bloccato') === 0) {
          setError(msg)
        } else {
          setError('Errore di verifica: ' + msg)
        }
        return
      }
      var rows = result.data || []
      if (rows.length > 0) {
        clearLock()
        setPin('')
        if (props.onConfirmed) props.onConfirmed(rows[0])
      } else {
        var f = getFails() + 1
        localStorage.setItem('icg_pin_fail_count', String(f))
        if (f >= MAX_FAILS) {
          var until = nowMs() + LOCK_MINUTES * 60 * 1000
          localStorage.setItem('icg_pin_lock_until', String(until))
          setLockUntil(until)
          setError('Troppi tentativi errati. Inserimento bloccato su questo dispositivo.')
        } else {
          setError('Nome o PIN non corretti. Dopo 5 errori sullo stesso nome, quel PIN resta bloccato per 15 minuti.')
        }
        setPin('')
      }
    })
  }

  if (!props.open) return null

  var locked = isLocked()
  var nessunUtente = !loadingList && utenti.length === 0

  return (
    <div className="fixed inset-0 bg-black bg-opacity-60 z-50 flex items-center justify-center p-4">
      <div className="bg-white rounded-xl shadow-2xl w-full max-w-sm">
        <div className="px-6 py-4 border-b border-gray-200">
          <h2 className="text-lg font-semibold text-gray-900">{props.title || 'Conferma con PIN'}</h2>
        </div>
        <div className="p-6">
          <p className="text-sm text-gray-600 mb-4">
            {props.message || 'Tocca il tuo nome e inserisci il tuo PIN personale a 6 cifre per confermare l\'operazione a tuo nome.'}
          </p>

          {error && (
            <div className="mb-4 p-3 bg-red-50 border border-red-200 rounded-lg text-sm text-red-800">{error}</div>
          )}

          {locked && (
            <div className="mb-4 p-3 bg-amber-50 border border-amber-200 rounded-lg text-sm text-amber-800">
              Inserimento bloccato. Riprova tra {tempoRimasto()}.
            </div>
          )}

          {nessunUtente && !error && (
            <div className="mb-4 p-3 bg-amber-50 border border-amber-200 rounded-lg text-sm text-amber-800">
              Nessun utente con PIN impostato. Ogni persona deve prima impostare il proprio PIN dal proprio profilo.
            </div>
          )}

          <form onSubmit={handleVerify} autoComplete="off">

            {/* Elenco nomi da toccare (niente menu' nativo: affidabile su iPad) */}
            <label className="block text-xs font-medium text-gray-700 mb-1">Chi sei</label>
            {loadingList ? (
              <div className="mb-4 py-4 text-center text-sm text-gray-400">Caricamento...</div>
            ) : (
              <div className="mb-4 max-h-52 overflow-y-auto border border-gray-200 rounded-lg divide-y divide-gray-100">
                {utenti.map(function(u) {
                  var attivo = selectedUserId === u.id
                  return (
                    <button
                      key={u.id}
                      type="button"
                      onClick={function() { selezionaUtente(u.id) }}
                      disabled={locked || loading}
                      className={
                        'w-full text-left px-4 py-3 text-sm flex items-center justify-between ' +
                        (attivo ? 'bg-wine-700 text-white font-medium' : 'bg-white text-gray-800 hover:bg-gray-50')
                      }
                    >
                      <span>{u.nome}</span>
                      {attivo && <span className="text-base">&#10003;</span>}
                    </button>
                  )
                })}
              </div>
            )}

            <label className="block text-xs font-medium text-gray-700 mb-1">PIN</label>
            {/* Campo NON credenziale: vedi la nota in testa al file. */}
            <input
              type="text"
              name="icg-codice-conferma"
              inputMode="numeric"
              autoComplete="off"
              autoCorrect="off"
              autoCapitalize="off"
              spellCheck={false}
              data-lpignore="true"
              data-1p-ignore="true"
              data-form-type="other"
              style={MASCHERA_PIN}
              value={pin}
              onChange={function(e) { setPin(e.target.value.replace(/[^0-9]/g, '').slice(0, 6)) }}
              maxLength={6}
              disabled={locked || loading || nessunUtente || !selectedUserId}
              placeholder="••••••"
              className="w-full px-3 py-3 border border-gray-300 rounded-lg text-center text-2xl tracking-widest focus:outline-none focus:ring-2 focus:ring-wine-500 disabled:bg-gray-100"
            />
            <div className="flex gap-3 mt-5">
              <button
                type="button"
                onClick={function() { if (props.onCancel) props.onCancel() }}
                className="flex-1 px-4 py-2 border border-gray-300 rounded-lg text-sm text-gray-700 hover:bg-gray-50"
              >
                Annulla
              </button>
              <button
                type="submit"
                disabled={locked || loading || nessunUtente || !selectedUserId}
                className="flex-1 bg-wine-700 hover:bg-wine-800 disabled:bg-wine-300 text-white px-4 py-2 rounded-lg text-sm font-medium"
              >
                {loading ? 'Verifica...' : 'Conferma'}
              </button>
            </div>
          </form>
        </div>
      </div>
    </div>
  )
}
