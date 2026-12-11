import { createContext, useContext, useState, useEffect, useRef } from 'react'
import { supabase } from './supabase'

var AuthContext = createContext(null)

// ============================================================
// Elenco delle funzioni/menu' del sistema.
// type 'standard' = livelli none/read/write. E' l'UNICO tipo esistente:
//                   il vecchio type 'cassa' (none/light/full) non e' piu'
//                   usato da nessuna voce da quando il permesso cassa e'
//                   stato spezzato in reception e ristorante.
// loginReale true = ramo che il PIN NON puo' sbloccare: richiede
//                   il login vero (il database ricontrolla chi sei).
//                   Nella matrice permessi viene mostrato con un
//                   colore diverso.
// gruppo '<key>'  = raggruppa la voce sotto un'intestazione nella
//                   matrice permessi (vedi GRUPPI_FEATURE piu' sotto).
//                   E' SOLO estetico: il permesso resta sulla voce.
// Unica fonte di verita': importata anche da UserManagement.
//
// NOTA su eventi_richieste (migrazione 65, 16/11/2026): chi ha
//   «Richieste» in MODIFICA (e non «Scheda» in modifica) crea e
//   modifica SOLO eventi in stato Richiesta, firmando col PIN. Il
//   livello «lettura» su Richieste vale come «nessuno». Per VEDERE gli
//   eventi serve comunque «Scheda» almeno in lettura.
//
// NOTA sui due rami CAMERE (Dashboard HotelInCloud):
//   hic_operativo — occupazione, ospiti, camere, anticipo.
//   hic_economico — fatturato lordo/netto, canali, consumi.
// La voce di menu' compare a chi ha almeno uno dei due. Le schede
// non concesse NON esistono: non compaiono spente o grigie.
// Sono dati in SOLA LETTURA, quindi 'read' basta per vedere tutto;
// il livello 'write' su hic_economico servira' per marcare a mano
// quali prenotazioni sono eventi (pannello in arrivo).
// ============================================================
export var FEATURES = [
  { key: 'prenotazioni',         label: 'Prenotazioni',         type: 'standard', gruppo: 'prenotazioni' },
  { key: 'importa_prenotazioni', label: 'Importa',              type: 'standard', gruppo: 'prenotazioni' },
  { key: 'normalizza_prenotazioni', label: 'Normalizza',        type: 'standard', gruppo: 'prenotazioni' },
  { key: 'limiti',               label: 'Limiti coperti',       type: 'standard', gruppo: 'prenotazioni' },
  { key: 'alert_prenotazioni',   label: 'Alert',                type: 'standard', gruppo: 'prenotazioni' },
  { key: 'eventi',               label: 'Scheda',               type: 'standard', gruppo: 'eventi' },
  { key: 'eventi_richieste',     label: 'Richieste',            type: 'standard', gruppo: 'eventi' },
  { key: 'eventi_economia',      label: 'Economia',             type: 'standard', gruppo: 'eventi' },
  { key: 'hic_operativo',        label: 'Operativo',            type: 'standard', gruppo: 'camere' },
  { key: 'hic_economico',        label: 'Economico',            type: 'standard', gruppo: 'camere' },
  { key: 'clienti',              label: 'Clienti',              type: 'standard' },
  { key: 'clienti_sospetti',     label: 'Nomi sospetti',        type: 'standard' },
  { key: 'sale',                 label: 'Sale e Tavoli',        type: 'standard' },
  { key: 'staff',                label: 'Staff',                type: 'standard' },
  { key: 'turni',                label: 'Turni',                type: 'standard' },
  { key: 'cassa_reception',      label: 'Cassa Reception',      type: 'standard', gruppo: 'cassa' },
  { key: 'cassa_ristorante',     label: 'Cassa Ristorante',     type: 'standard', gruppo: 'cassa' },
  { key: 'totali_cassa',         label: 'Totali sensibili',     type: 'standard', gruppo: 'cassa' },
  { key: 'cassaforte',           label: 'Cassaforte',           type: 'standard', gruppo: 'cassa' },
  { key: 'variabili_cassa',      label: 'Variabili',            type: 'standard', gruppo: 'cassa' },
  { key: 'centri_costo',         label: 'Centri di costo',      type: 'standard', gruppo: 'cassa' },
  { key: 'ordini_bordo',         label: 'Ordini',               type: 'standard', gruppo: 'bordo' },
  { key: 'listino_bordo',        label: 'Listino',              type: 'standard', gruppo: 'bordo' },
  { key: 'gift_card',            label: 'Gift Card',            type: 'standard', gruppo: 'esperienze' },
  { key: 'wine_tour',            label: 'Wine Tour',            type: 'standard', gruppo: 'esperienze' },
  { key: 'cooking_class',        label: 'Cooking Class',        type: 'standard', gruppo: 'esperienze' },
  { key: 'stipendi',             label: 'Stipendi',             type: 'standard' },
  { key: 'campagna_riepilogo',   label: 'Riepilogo',            type: 'standard', gruppo: 'campagna' },
  { key: 'campagna_importa',     label: 'Importa',              type: 'standard', gruppo: 'campagna' },
  { key: 'campagna_stipendi',    label: 'In stipendi',          type: 'standard', gruppo: 'campagna' },
  { key: 'impostazioni',         label: 'Impostazioni',         type: 'standard' },
  { key: 'utenti',               label: 'Utenti App',           type: 'standard', loginReale: true }
]

// ============================================================
// GRUPPI_FEATURE — raggruppamento VISIVO delle voci nella matrice
// permessi (UserManagement), per rispecchiare la struttura del menu'
// laterale (voce padre + rami). NON sono permessi: il permesso vero
// resta sulle voci figlie di FEATURES.
//
// LEGGE DEL PROGETTO: ogni menu' con piu' rami deve avere il suo
// gruppo qui e le sue voci figlie marcate con `gruppo: '<key>'` in
// FEATURES (con etichette corte, perche' l'intestazione mostra gia'
// il nome del gruppo). Le voci senza `gruppo` restano righe singole.
//
// Per aggiungere un gruppo (es. Cassa) bastano due mosse:
//   1) aggiungere qui: { key: 'cassa', label: 'Cassa', icon: '💰' }
//   2) mettere `gruppo: 'cassa'` sulle relative voci di FEATURES
//      (cassa, cassaforte, totali_cassa, variabili_cassa, centri_costo).
// Le voci di uno stesso gruppo conviene tenerle vicine in FEATURES.
// ============================================================
export var GRUPPI_FEATURE = [
  { key: 'prenotazioni', label: 'Prenotazioni',  icon: '📅' },
  { key: 'eventi',       label: 'Eventi',        icon: '🎉' },
  { key: 'camere',       label: 'Camere',        icon: '🛏️' },
  { key: 'cassa',        label: 'Cassa',         icon: '💰' },
  { key: 'bordo',        label: 'Bordo piscina', icon: '🍹' },
  { key: 'esperienze',   label: 'Esperienze',    icon: '🎁' },
  { key: 'campagna',     label: 'Campagna',      icon: '🌾' }
]

// Rami che il PIN non puo' sbloccare (richiedono login reale).
// Per ora solo "utenti"; se in futuro se ne aggiungono, basta
// mettere loginReale:true nella riga di FEATURES qui sopra.
export function featureRichiedeLoginReale(feature) {
  for (var i = 0; i < FEATURES.length; i++) {
    if (FEATURES[i].key === feature) return FEATURES[i].loginReale === true
  }
  return false
}

// ============================================================
// Permessi predefiniti per ruolo.
// Usato come fallback se un profilo non ha ancora il jsonb popolato.
//
// ⚠️ SECONDA COPIA (regola 31): dalla migrazione 59 gli stessi valori
// vivono anche nel database, tabella permessi_ruolo, letta dalla
// funzione permesso_utente() che decide le scritture degli Eventi.
// Chi cambia un valore qui deve cambiarlo LA' con una migrazione,
// nello stesso commit. Due copie diverse = la pagina mostra un
// pulsante che il database poi rifiuta (o il contrario).
// ============================================================
export var DEFAULT_PERMS_BY_ROLE = {
  super_admin: { prenotazioni: 'write', importa_prenotazioni: 'write', normalizza_prenotazioni: 'write', limiti: 'write', alert_prenotazioni: 'write', eventi: 'write', eventi_richieste: 'write', eventi_economia: 'write', hic_operativo: 'write', hic_economico: 'write', clienti: 'write', clienti_sospetti: 'write', sale: 'write', staff: 'write', turni: 'write', cassa_reception: 'write', cassa_ristorante: 'write', cassaforte: 'write', totali_cassa: 'write', variabili_cassa: 'write', centri_costo: 'write', ordini_bordo: 'write', listino_bordo: 'write', gift_card: 'write', wine_tour: 'write', cooking_class: 'write', stipendi: 'write', campagna_riepilogo: 'write', campagna_importa: 'write', campagna_stipendi: 'write', impostazioni: 'write', utenti: 'write' },
  proprieta:   { prenotazioni: 'write', importa_prenotazioni: 'none',  normalizza_prenotazioni: 'none', limiti: 'write', alert_prenotazioni: 'write', eventi: 'read', eventi_richieste: 'none', eventi_economia: 'read', hic_operativo: 'write', hic_economico: 'write', clienti: 'write', clienti_sospetti: 'none',  sale: 'read',  staff: 'none',  turni: 'none',  cassa_reception: 'read', cassa_ristorante: 'read', cassaforte: 'write', totali_cassa: 'write', variabili_cassa: 'write', centri_costo: 'write', ordini_bordo: 'read',  listino_bordo: 'none',  gift_card: 'write', wine_tour: 'write', cooking_class: 'write', stipendi: 'write', campagna_riepilogo: 'write', campagna_importa: 'write', campagna_stipendi: 'write', impostazioni: 'none',  utenti: 'none' },
  direttore:   { prenotazioni: 'write', importa_prenotazioni: 'write', normalizza_prenotazioni: 'none', limiti: 'write', alert_prenotazioni: 'write', eventi: 'write', eventi_richieste: 'write', eventi_economia: 'write', hic_operativo: 'write', hic_economico: 'write', clienti: 'write', clienti_sospetti: 'write', sale: 'read',  staff: 'write', turni: 'write', cassa_reception: 'write', cassa_ristorante: 'write', cassaforte: 'write', totali_cassa: 'write', variabili_cassa: 'write', centri_costo: 'write', ordini_bordo: 'write', listino_bordo: 'write', gift_card: 'write', wine_tour: 'write', cooking_class: 'write', stipendi: 'none',  campagna_riepilogo: 'write', campagna_importa: 'write', campagna_stipendi: 'write', impostazioni: 'write', utenti: 'none' },
  reception:   { prenotazioni: 'write', importa_prenotazioni: 'none',  normalizza_prenotazioni: 'none', limiti: 'none', alert_prenotazioni: 'none', eventi: 'read', eventi_richieste: 'write', eventi_economia: 'none',  hic_operativo: 'read',  hic_economico: 'none',  clienti: 'write', clienti_sospetti: 'none',  sale: 'read',  staff: 'read',  turni: 'none',  cassa_reception: 'write', cassa_ristorante: 'write', cassaforte: 'none',  totali_cassa: 'none', variabili_cassa: 'none', centri_costo: 'none', ordini_bordo: 'write', listino_bordo: 'write', gift_card: 'write', wine_tour: 'write', cooking_class: 'write', stipendi: 'none',  campagna_riepilogo: 'none', campagna_importa: 'none', campagna_stipendi: 'none', impostazioni: 'none',  utenti: 'none' },
  sala:        { prenotazioni: 'write', importa_prenotazioni: 'none',  normalizza_prenotazioni: 'none', limiti: 'none', alert_prenotazioni: 'none', eventi: 'read', eventi_richieste: 'none', eventi_economia: 'none',  hic_operativo: 'none',  hic_economico: 'none',  clienti: 'write', clienti_sospetti: 'none',  sale: 'read',  staff: 'none',  turni: 'none',  cassa_reception: 'write', cassa_ristorante: 'write', cassaforte: 'none',  totali_cassa: 'none', variabili_cassa: 'none', centri_costo: 'none', ordini_bordo: 'write', listino_bordo: 'write', gift_card: 'read',  wine_tour: 'read',  cooking_class: 'read',  stipendi: 'none',  campagna_riepilogo: 'none', campagna_importa: 'none', campagna_stipendi: 'none', impostazioni: 'none',  utenti: 'none' },
  cucina:      { prenotazioni: 'read',  importa_prenotazioni: 'none',  normalizza_prenotazioni: 'none', limiti: 'none', alert_prenotazioni: 'none', eventi: 'read', eventi_richieste: 'none', eventi_economia: 'none',  hic_operativo: 'none',  hic_economico: 'none',  clienti: 'read',  clienti_sospetti: 'none',  sale: 'none',  staff: 'none',  turni: 'none',  cassa_reception: 'none', cassa_ristorante: 'none', cassaforte: 'none',  totali_cassa: 'none', variabili_cassa: 'none', centri_costo: 'none', ordini_bordo: 'none',  listino_bordo: 'none',  gift_card: 'none',  wine_tour: 'none',  cooking_class: 'none',  stipendi: 'none',  campagna_riepilogo: 'none', campagna_importa: 'none', campagna_stipendi: 'none', impostazioni: 'none',  utenti: 'none' }
}

// Pavimento di sicurezza per ruoli non previsti.
var BASE_FALLBACK = { prenotazioni: 'write', importa_prenotazioni: 'none', normalizza_prenotazioni: 'none', limiti: 'none', alert_prenotazioni: 'none', eventi: 'none', eventi_richieste: 'none', eventi_economia: 'none', hic_operativo: 'none', hic_economico: 'none', clienti: 'write', clienti_sospetti: 'none', sale: 'none', staff: 'none', turni: 'none', cassa_reception: 'none', cassa_ristorante: 'none', cassaforte: 'none', totali_cassa: 'none', variabili_cassa: 'none', centri_costo: 'none', ordini_bordo: 'none', listino_bordo: 'none', gift_card: 'none', wine_tour: 'none', cooking_class: 'none', stipendi: 'none', campagna_riepilogo: 'none', campagna_importa: 'none', campagna_stipendi: 'none', impostazioni: 'none', utenti: 'none' }

export function defaultPermissionsForRole(role) {
  return DEFAULT_PERMS_BY_ROLE[role] || BASE_FALLBACK
}

// Durata di default dell'elevazione se Impostazioni non fornisce un valore.
var ELEVAZIONE_DEFAULT_MINUTI = 5

// Le schede dell'app aperte sullo stesso dispositivo (vedi ELEVAZIONE
// RIMASTA APERTA dentro AuthProvider): il lucchetto che tiene la scheda
// alzata, il canale per avvisarsi, e quanto si aspetta prima di guardare.
var LUCCHETTO_ELEVAZIONE = 'icg_scheda_alzata'
var CANALE_ELEVAZIONE = 'icg_elevazione'
var ATTESA_SCHEDE_MS = 1000

export function AuthProvider(props) {
  var sessionState = useState(null)
  var session = sessionState[0]
  var setSession = sessionState[1]

  var profileState = useState(null)
  var profile = profileState[0]
  var setProfile = profileState[1]

  var loadingState = useState(true)
  var loading = loadingState[0]
  var setLoading = loadingState[1]

  // ----------------------------------------------------------
  // Stato ELEVAZIONE (Funzione C)
  //   elevazione = null quando si e' al base.
  //   Quando attiva: { user_id, nome, role, permissions, scadenza }
  //   scadenza e' un timestamp (ms) oltre il quale si torna al base.
  // ----------------------------------------------------------
  var elevazioneState = useState(null)
  var elevazione = elevazioneState[0]
  var setElevazione = elevazioneState[1]

  // Secondi residui prima della scadenza (per la barra/timer nel Layout).
  var secondiResiduiState = useState(0)
  var secondiResidui = secondiResiduiState[0]
  var setSecondiResidui = secondiResiduiState[1]

  var elevazioneTimerRef = useRef(null)

  // ----------------------------------------------------------
  // GETTONE DI ELEVAZIONE (migrazione 60, regola 55)
  //
  // Il PIN si verifica nel database con apri_elevazione(), che
  // restituisce anche un GETTONE (codice casuale) e la sua SCADENZA.
  // Il gettone vale solo su questa postazione (l'utente loggato) e
  // solo fino alla scadenza. Le scritture che lo chiedono (oggi
  // quelle degli Eventi) lo presentano al database, che sa cosi'
  // CHI sta firmando: il Direttore elevato sul PC della reception
  // risulta Direttore.
  //
  // Qui si tiene il gettone, MAI il PIN (regola 38).
  //
  // Sta in un ref oltre che dentro l'elevazione perche'
  // terminaElevazione viene chiamata anche da funzioni create al
  // montaggio (ascolto del logout, timer), che vedrebbero lo stato
  // vecchio.
  // ----------------------------------------------------------
  var gettoneRef = useRef(null)

  // Scadenza (ms) dell'elevazione di QUESTA scheda, 0 = non alzata. In
  // un ref per lo stesso motivo: la legge l'ascolto del canale.
  var scadenzaRef = useRef(0)

  // ----------------------------------------------------------
  // ELEVAZIONE RIMASTA APERTA (migrazione 76)
  //
  // L'elevazione vive nella memoria della pagina, il suo gettone nel
  // database. Ricaricando la pagina la fascia «Attivo come...» sparisce,
  // ma il gettone resterebbe aperto fino alla scadenza: la postazione
  // sarebbe alzata senza che nessuno lo veda. Percio' all'avvio l'app
  // chiude le elevazioni rimaste aperte di questo login su questo
  // dispositivo (chiudi_elevazioni_sessione: mai le firme, mai gli
  // altri dispositivi).
  //
  // UNA SECONDA SCHEDA NON ABBASSA LA PRIMA (decisione del 10/12/2026):
  // per il database aprire una scheda nuova e' uguale a ricaricare, e
  // l'import delle prenotazioni ne apre una da solo («Apri in Eventi»).
  // Quindi prima si guarda se un'altra scheda e' alzata:
  //   - se c'e', non si chiude niente: la fascia si vede li';
  //   - se non c'e', si chiude.
  //
  // COME SI CAPISCE (corretto l'11/12/2026): la scheda alzata tiene un
  // LUCCHETTO del browser (Web Locks). Le altre lo leggono senza che
  // lei debba fare niente, e il browser lo toglie da solo quando la
  // scheda si chiude, si ricarica o si blocca. La prima versione
  // chiedeva «chi e' alzato?» sul canale e aspettava un secondo: una
  // scheda lenta a rispondere veniva abbassata. Il canale resta come
  // seconda strada per i browser senza lucchetti.
  //
  // Quando una scheda alzata viene chiusa avvisa le altre, che rifanno
  // lo stesso controllo. Se un gettone viene chiuso, chi mostrasse
  // ancora la fascia riceve «chiusa» e torna al base.
  //
  // ⚠️ Si chiama all'avvio e all'uscita di un'altra scheda, MAI da
  // onAuthStateChange: quello scatta anche al rinnovo del login e
  // abbasserebbe la postazione da solo.
  // ----------------------------------------------------------
  var canaleRef = useRef(null)
  var rispostaRef = useRef(false)
  var attesaRef = useRef(null)
  var rilasciaRef = useRef(null)

  // Condiviso: due schede possono essere alzate insieme.
  function prendiLucchetto() {
    if (rilasciaRef.current || !navigator.locks) return
    var finche = new Promise(function(ok) { rilasciaRef.current = ok })
    navigator.locks.request(LUCCHETTO_ELEVAZIONE, { mode: 'shared' }, function() { return finche })
      .then(function() {}, function() {})
  }

  function lasciaLucchetto() {
    if (rilasciaRef.current) rilasciaRef.current()
    rilasciaRef.current = null
  }

  // Promessa di true/false: c'e' una scheda che tiene il lucchetto?
  function lucchettoPreso() {
    if (!navigator.locks) return Promise.resolve(false)
    return navigator.locks.query().then(function(stato) {
      return (stato.held || []).some(function(l) { return l.name === LUCCHETTO_ELEVAZIONE })
    }, function() { return false })
  }

  function schedaAlzata() {
    return gettoneRef.current !== null && scadenzaRef.current > Date.now()
  }

  function avvisaSchede(tipo) {
    if (!canaleRef.current) return
    try { canaleRef.current.postMessage(tipo) } catch (e) { /* niente: al peggio si chiude un'elevazione in piu' */ }
  }

  function chiudiElevazioneRimasta() {
    attesaRef.current = null
    lucchettoPreso().then(function(preso) {
      // Un'altra scheda e' alzata, o qualcuno e' entrato col PIN proprio
      // qui nel frattempo: l'elevazione si vede, non si tocca.
      if (preso || rispostaRef.current || schedaAlzata()) return
      supabase.rpc('chiudi_elevazioni_sessione').then(function(r) {
        if (r.error) {
          console.warn('Elevazione rimasta aperta non chiusa:', r.error.message)
          return
        }
        if (r.data > 0) avvisaSchede('chiusa')
      }, function() {})
    })
  }

  function controllaElevazioneRimasta() {
    if (schedaAlzata()) return
    if (attesaRef.current) clearTimeout(attesaRef.current)
    rispostaRef.current = false
    // L'attesa serve anche al lucchetto: ricaricando, quello della pagina
    // di prima deve fare in tempo a sparire.
    avvisaSchede('chi_e_alzato')
    attesaRef.current = setTimeout(chiudiElevazioneRimasta, ATTESA_SCHEDE_MS)
  }

  useEffect(function() {
    if (typeof window.BroadcastChannel === 'function') {
      canaleRef.current = new window.BroadcastChannel(CANALE_ELEVAZIONE)
      canaleRef.current.onmessage = function(e) {
        if (e.data === 'chi_e_alzato') {
          if (schedaAlzata()) avvisaSchede('io')
        } else if (e.data === 'io') {
          rispostaRef.current = true
        } else if (e.data === 'uscita') {
          controllaElevazioneRimasta()
        } else if (e.data === 'chiusa') {
          if (schedaAlzata()) terminaElevazione(false)
        }
      }
    }

    // La scheda si chiude o si ricarica (non e' messa solo da parte).
    function inUscita(e) {
      if (!e.persisted && schedaAlzata()) avvisaSchede('uscita')
    }
    window.addEventListener('pagehide', inUscita)

    return function() {
      window.removeEventListener('pagehide', inUscita)
      if (attesaRef.current) { clearTimeout(attesaRef.current); attesaRef.current = null }
      if (canaleRef.current) { canaleRef.current.close(); canaleRef.current = null }
      lasciaLucchetto()
    }
  }, [])

  useEffect(function() {
    supabase.auth.getSession().then(function(result) {
      setSession(result.data.session)
      if (result.data.session) {
        loadProfile(result.data.session.user.id)
        controllaElevazioneRimasta()
      } else {
        setLoading(false)
      }
    })

    var listener = supabase.auth.onAuthStateChange(function(event, newSession) {
      setSession(newSession)
      if (newSession) {
        loadProfile(newSession.user.id)
      } else {
        setProfile(null)
        setLoading(false)
      }
      // Solo un vero logout (o assenza di sessione) annulla l'elevazione.
      // Gli eventi di routine (rinnovo del token, ritorno in primo piano)
      // NON devono spegnerla, altrimenti la finestra cade da sola.
      // A sessione chiusa il database non accetta piu' chiamate da
      // questa postazione: il gettone lo chiude signOut() PRIMA di uscire.
      if (event === 'SIGNED_OUT' || !newSession) {
        terminaElevazione(false)
      }
    })

    return function() {
      listener.data.subscription.unsubscribe()
      if (elevazioneTimerRef.current) clearInterval(elevazioneTimerRef.current)
    }
  }, [])

  // ----------------------------------------------------------
  // COLONNE DEL PROFILO — elencate per nome, mai select('*').
  //
  // In user_profiles vivono anche pin_hash, pin_failed_attempts e
  // pin_locked_until. Dalla migrazione 59 chi si collega dal browser
  // NON puo' leggerle: un select('*') fallirebbe, il profilo non si
  // caricherebbe e l'utente vedrebbe un'app vuota senza nessun
  // messaggio d'errore.
  //
  // Il PIN si legge solo dentro le funzioni del database
  // (apri_elevazione, apri_firma, verify_pin_utente, set_pin, reset_pin), che
  // girano coi permessi del proprietario. Qui non serve, e quindi qui
  // non si chiede.
  //
  // ⚠️ Chi aggiunge una colonna a user_profiles e la vuole nel
  // profilo deve aggiungerla a questo elenco: non arriva da sola.
  // ----------------------------------------------------------
  var COLONNE_PROFILO = 'id, first_name, last_name, display_name, role, is_active, created_at, updated_at, permissions'

  function loadProfile(userId) {
    supabase
      .from('user_profiles')
      .select(COLONNE_PROFILO)
      .eq('id', userId)
      .single()
      .then(function(result) {
        if (!result.error) {
          setProfile(result.data)
        }
        setLoading(false)
      })
  }

  function signIn(email, password) {
    return supabase.auth.signInWithPassword({ email: email, password: password })
  }

  // Prima si chiude il gettone (per farlo serve ancora il login),
  // poi si esce. Se la chiusura fallisce si esce lo stesso: il gettone
  // scade da solo e vale solo per questa postazione.
  function signOut() {
    var g = gettoneRef.current
    terminaElevazione(false)
    var chiusura = g
      ? supabase.rpc('chiudi_elevazione', { p_gettone: g }).then(function() { return null }, function() { return null })
      : Promise.resolve(null)
    return chiusura.then(function() {
      return supabase.auth.signOut()
    }).then(function() {
      setSession(null)
      setProfile(null)
    })
  }

  // ----------------------------------------------------------
  // ELEVAZIONE — avvio, rinnovo, termine, tic del timer
  // ----------------------------------------------------------

  // Fa partire (o rinnova) il tic al secondo che aggiorna i secondi
  // residui e, alla scadenza, riporta automaticamente al base.
  function avviaTimer(scadenza) {
    if (elevazioneTimerRef.current) clearInterval(elevazioneTimerRef.current)
    function aggiorna() {
      var ms = scadenza - Date.now()
      if (ms <= 0) {
        setSecondiResidui(0)
        // Scaduta: nel database il gettone e' gia' scaduto da solo.
        terminaElevazione(false)
      } else {
        setSecondiResidui(Math.ceil(ms / 1000))
      }
    }
    aggiorna()
    elevazioneTimerRef.current = setInterval(aggiorna, 1000)
  }

  // Durata accettata dalla scadenza del database. Fuori da questa
  // finestra l'orologio del dispositivo e' sbagliato (es. PC indietro
  // di ore): allora il timer usa i minuti, e comunque il database
  // rifiuta il gettone alla SUA scadenza, non a quella del timer.
  var DURATA_MIN_MS = 10 * 1000
  var DURATA_MAX_MS = 12 * 60 * 60 * 1000

  // Attiva l'elevazione con i dati verificati (info).
  // info = la riga di apri_elevazione (finestra ConfermaPin):
  //   { user_id, nome, role, permissions, gettone, scadenza }
  // La durata la decide il database (Impostazioni -> minuti di
  // elevazione): si usa la scadenza del gettone. Il parametro minuti
  // resta solo come ripiego se la scadenza manca o non e' credibile.
  //
  // Una nuova elevazione (Estendi, o un'altra persona) sostituisce la
  // precedente: il gettone vecchio si chiude nel database.
  function attivaElevazione(info, minuti) {
    var vecchio = gettoneRef.current
    var nuovo = info.gettone || null
    if (vecchio && vecchio !== nuovo) {
      supabase.rpc('chiudi_elevazione', { p_gettone: vecchio }).then(function() {}, function() {})
    }
    gettoneRef.current = nuovo

    var scadenza = null
    if (info.scadenza) {
      var ms = Date.parse(info.scadenza) - Date.now()
      if (!isNaN(ms) && ms >= DURATA_MIN_MS && ms <= DURATA_MAX_MS) {
        scadenza = Date.now() + ms
      }
    }
    if (scadenza === null) {
      var durata = (minuti && minuti > 0) ? minuti : ELEVAZIONE_DEFAULT_MINUTI
      scadenza = Date.now() + durata * 60 * 1000
    }
    var dato = {
      user_id: info.user_id,
      nome: info.nome,
      role: info.role,
      permissions: (info.permissions && typeof info.permissions === 'object') ? info.permissions : null,
      gettone: nuovo,
      scadenza: scadenza
    }
    scadenzaRef.current = scadenza
    prendiLucchetto()
    setElevazione(dato)
    avviaTimer(scadenza)
  }

  // Torna al base: spegne l'elevazione e ferma il timer.
  // chiudiNelDb: se non e' false, chiude anche il gettone nel database
  // (pulsante "Torna al base"). Il timer scaduto e il logout passano
  // false: il primo perche' il gettone e' gia' scaduto, il secondo
  // perche' l'ha gia' chiuso signOut().
  //
  // (La vecchia rinnovaElevazione e' stata tolta: nessuno la chiamava,
  // e allungava il timer della pagina senza allungare il gettone.
  // Per estendere si reinserisce il PIN: nuovo gettone.)
  function terminaElevazione(chiudiNelDb) {
    if (elevazioneTimerRef.current) {
      clearInterval(elevazioneTimerRef.current)
      elevazioneTimerRef.current = null
    }
    var g = gettoneRef.current
    gettoneRef.current = null
    scadenzaRef.current = 0
    lasciaLucchetto()
    if (g && chiudiNelDb !== false) {
      supabase.rpc('chiudi_elevazione', { p_gettone: g }).then(function() {}, function() {})
    }
    setSecondiResidui(0)
    setElevazione(null)
  }

  // Il gettone da presentare alle scritture che lo chiedono (Eventi).
  // null = nessuna elevazione: il database fa firmare l'utente loggato.
  function gettoneElevazione() {
    return gettoneRef.current
  }

  var elevato = elevazione !== null

  // ----------------------------------------------------------
  // PERMESSI per funzione.
  // Se elevati, si guardano ruolo/permessi dell'utente elevato;
  // altrimenti quelli del profilo base loggato.
  // ----------------------------------------------------------

  // Ruolo/permessi "efficaci": elevazione se attiva, altrimenti base.
  function ruoloEfficace() {
    if (elevato) return elevazione.role
    return profile ? profile.role : null
  }

  function permessiEfficaci() {
    if (elevato) {
      if (elevazione.permissions) return elevazione.permissions
      return defaultPermissionsForRole(elevazione.role)
    }
    if (!profile) return {}
    if (profile.permissions && typeof profile.permissions === 'object') {
      return profile.permissions
    }
    return defaultPermissionsForRole(profile.role)
  }

  // Mantengo currentPermissions per compatibilita' con chi la usa gia'.
  function currentPermissions() {
    return permessiEfficaci()
  }

  function permissionLevel(feature) {
    var role = ruoloEfficace()
    if (!role) return 'none'
    if (role === 'super_admin') {
      return 'write'
    }
    var perms = permessiEfficaci()
    return perms[feature] || 'none'
  }

  function canView(feature) {
    return permissionLevel(feature) !== 'none'
  }

  function canEdit(feature) {
    var lvl = permissionLevel(feature)
    return lvl === 'write'
  }

  // ----------------------------------------------------------
  // isSuperAdminReale — l'ULTIMO controllo basato sul ruolo.
  //
  // Il vecchio sistema a ruoli (hasRole, canWrite) e' stato rimosso:
  // ogni pulsante dell'app si protegge con canEdit(feature), che
  // onora la matrice dei permessi e l'elevazione col PIN (regola 35).
  //
  // Resta questa sola funzione, e ha un mestiere preciso: dire se il
  // PROFILO BASE LOGGATO e' super_admin, ignorando deliberatamente
  // l'elevazione. Serve dove nemmeno il PIN deve poter aprire, e oggi
  // c'e' un solo posto: la durata dell'elevazione stessa, dentro
  // Impostazioni. Senza questo controllo si chiuderebbe un anello:
  // mi elevo col PIN e la prima cosa che posso fare e' allungare la
  // durata dell'elevazione.
  //
  // ⚠️ Il nome dice che cosa fa apposta. NON usarla per proteggere un
  // pulsante qualunque: quello e' esattamente il modo in cui era nata
  // la regola 35. Se serve limitare una funzione, si usa canEdit.
  // ----------------------------------------------------------
  function isSuperAdminReale() {
    if (!profile) return false
    return profile.role === 'super_admin'
  }

  var user = session ? session.user : null

  var value = {
    session: session,
    user: user,
    profile: profile,
    loading: loading,
    signIn: signIn,
    signOut: signOut,
    permissionLevel: permissionLevel,
    canView: canView,
    canEdit: canEdit,
    currentPermissions: currentPermissions,
    isSuperAdminReale: isSuperAdminReale,
    // --- Elevazione (Funzione C) ---
    elevazione: elevazione,
    elevato: elevato,
    secondiResidui: secondiResidui,
    attivaElevazione: attivaElevazione,
    terminaElevazione: terminaElevazione,
    gettoneElevazione: gettoneElevazione,
    // --- Solo per la fase 1 degli Eventi: vedi Layout e App ---
    ruoloEfficace: ruoloEfficace
  }

  return (
    <AuthContext.Provider value={value}>
      {props.children}
    </AuthContext.Provider>
  )
}

export function useAuth() {
  var context = useContext(AuthContext)
  if (!context) {
    throw new Error('useAuth deve essere usato dentro AuthProvider')
  }
  return context
}
