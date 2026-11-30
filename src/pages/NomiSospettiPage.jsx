import { useState, useEffect } from 'react'
import { Link } from 'react-router-dom'
import { Search, AlertTriangle, Check, X, Users, Trash2, Pencil, Undo2, Phone } from 'lucide-react'
import { supabase } from '../lib/supabase'
import { useAuth } from '../lib/AuthContext'
import FusioneClienti, { EliminaCliente } from '../components/FusioneClienti'
import { TESTO_NOME_MANCANTE, nomeMancante, tuttoMaiuscolo, comeNome } from '../lib/nomiClienti'

// ============================================================
// NOMI SOSPETTI — migrazione 71 (30/11/2026)
// Disegno: 0.4–0.7 v76 e 0.10 v78; decisioni di Florestano del 30/11.
//
// Le schede clienti con un nome da sistemare, divise in sei gruppi.
// QUALI schede e in quale gruppo lo decide il database (funzione
// clienti_sospetti, regola 31): questa pagina mostra e fa agire.
//
// Le azioni, una scheda alla volta:
//   * Correggi        — nome e cognome a mano (come la scheda cliente);
//   * Mario Rossi     — le maiuscole giuste in un tocco;
//   * Svuota il nome  — il nome di riempimento («X», «-», …) diventa
//                       vuoto: la scheda mostra «(nome da aggiungere)»;
//   * Va bene così    — la scheda esce dall'elenco finché nome e
//                       cognome restano quelli (cliente_nome_ok);
//   * Unisci… / Elimina… — le finestre della migrazione 68, col PIN.
//
// Permessi (regola 35, canEdit e mai hasRole):
//   * la pagina: clienti_sospetti almeno in lettura (rotta in App.jsx);
//   * le azioni: clienti_sospetti in modifica; Correggi, Mario Rossi e
//     Svuota scrivono la scheda come la scheda cliente, quindi chiedono
//     anche Clienti in modifica; Unisci ed Elimina le controlla il
//     database (Clienti in modifica di chi firma col PIN).
// «Va bene così» firma col gettone dell'elevazione se c'è, altrimenti
// a nome di chi ha fatto il login (regola 55).
//
// Nessun menù nativo: solo pulsanti tappabili (iPad).
// ============================================================

var GRUPPI = [
  { k: '1 non è una persona', titolo: 'Non è una persona', spiega: 'Evento, festa, società, tavolo, prova… Di solito si unisce alla persona vera o si elimina.' },
  { k: '2 cognome «Gift»', titolo: 'Gift card', spiega: 'Schede create dalle gift card con «Gift…» al posto del cognome o «Beneficiario» al posto del nome.' },
  { k: '3 solo cognome', titolo: 'Nome di riempimento', spiega: 'Nome «X», «-», una lettera sola, uguale al cognome, oppure cognome vuoto.' },
  { k: '4 particella spezzata', titolo: 'Particella spezzata', spiega: '«De», «Di», «Della»… finiti da soli nel cognome o in fondo al nome.' },
  { k: '5 stesso nome', titolo: 'Stesso nome e cognome', spiega: 'Più schede con lo stesso nome e cognome: stessa persona da unire, oppure omonimi (allora «Va bene così»).' },
  { k: '6 solo maiuscolo', titolo: 'Tutto maiuscolo', spiega: 'Scritto tutto in maiuscolo: «Mario Rossi» lo sistema in un tocco.' }
]
var VA_BENE = 'va_bene'

var ETICHETTE_ORIGINE = {
  manual: 'a mano',
  hotel_in_cloud: 'Hotel in Cloud',
  import_excel: 'import Excel',
  import: 'import',
  website: 'dal sito'
}

function dataBreve(iso) {
  if (!iso) return ''
  var d = new Date(iso)
  return d.toLocaleDateString('it-IT', { day: '2-digit', month: '2-digit', year: 'numeric' })
}

function NomeCliente(props) {
  var c = props.c
  var cognome = String(c.last_name || '').trim()
  return (
    <span>
      {cognome === ''
        ? <span className="text-red-600 italic">(cognome mancante)</span>
        : <span>{c.last_name}</span>}
      {' '}
      {nomeMancante(c)
        ? <span className="text-gray-400 italic font-normal">{TESTO_NOME_MANCANTE}</span>
        : <span>{c.first_name}</span>}
    </span>
  )
}

export default function NomiSospettiPage() {
  var auth = useAuth()
  var puoAgire = auth.canEdit('clienti_sospetti')
  var puoScrivereScheda = puoAgire && auth.canEdit('clienti')

  var [righe, setRighe] = useState([])
  var [segnate, setSegnate] = useState([])
  var [caricando, setCaricando] = useState(true)
  var [erroreCarico, setErroreCarico] = useState(null)
  var [gruppo, setGruppo] = useState(GRUPPI[0].k)
  var [cerca, setCerca] = useState('')
  var [inCorso, setInCorso] = useState(null)
  var [messaggio, setMessaggio] = useState(null)
  var [errore, setErrore] = useState(null)
  var [modifica, setModifica] = useState(null)
  var [schedaFusione, setSchedaFusione] = useState(null)
  var [schedaElimina, setSchedaElimina] = useState(null)

  useEffect(function() {
    carica()
  }, [])

  function carica() {
    setCaricando(true)
    setErroreCarico(null)
    var p1 = supabase.rpc('clienti_sospetti')
    var p2 = supabase.from('customers')
      .select('id, first_name, last_name, phone, source, is_active, nome_ok_da_nome, nome_ok_il, nome_ok_come')
      .not('nome_ok_come', 'is', null)
      .is('merged_into', null)
      .order('nome_ok_il', { ascending: false })
    Promise.all([p1, p2]).then(function(res) {
      if (res[0].error) {
        setErroreCarico('Elenco non disponibile: ' + res[0].error.message)
      } else {
        setRighe(res[0].data || [])
      }
      if (!res[1].error) {
        // Si mostrano solo i «va bene così» ancora validi: se nome o
        // cognome sono cambiati, la scheda è già tornata nell'elenco.
        var valide = (res[1].data || []).filter(function(c) {
          return c.nome_ok_come === (c.last_name || '') + '|' + (c.first_name || '')
        })
        setSegnate(valide)
      }
      setCaricando(false)
    })
  }

  function conteggio(k) {
    var n = 0
    for (var i = 0; i < righe.length; i++) { if (righe[i].categoria === k) n++ }
    return n
  }

  function filtra(elenco) {
    var t = cerca.trim().toLowerCase()
    if (t === '') return elenco
    return elenco.filter(function(c) {
      var s = ((c.last_name || '') + ' ' + (c.first_name || '') + ' ' + (c.phone || '')).toLowerCase()
      return s.indexOf(t) !== -1
    })
  }

  function avvisa(testo) {
    setErrore(null)
    setMessaggio(testo)
  }

  // ---------- scritture sulla scheda (come la scheda cliente)
  function scriviNome(c, nome, cognome, testoFatto) {
    if (String(cognome || '').trim() === '') {
      setErrore('Il cognome non può restare vuoto.')
      return
    }
    setInCorso(c.id)
    setErrore(null)
    supabase.from('customers')
      .update({ first_name: String(nome || '').trim(), last_name: String(cognome).trim() })
      .eq('id', c.id)
      .then(function(res) {
        setInCorso(null)
        if (res.error) { setErrore('Non salvato: ' + res.error.message); return }
        setModifica(null)
        avvisa(testoFatto)
        carica()
      })
  }

  function segnaVaBene(c, ok) {
    setInCorso(c.id)
    setErrore(null)
    var g = auth.gettoneElevazione ? auth.gettoneElevazione() : null
    supabase.rpc('cliente_nome_ok', { p_gettone: g, p_id: c.id, p_ok: ok }).then(function(res) {
      setInCorso(null)
      if (res.error) {
        var msg = res.error.message || 'Errore sconosciuto'
        if (msg.indexOf('Elevazione') === 0 && auth.terminaElevazione) auth.terminaElevazione(false)
        setErrore('Non salvato: ' + msg)
        return
      }
      avvisa(ok
        ? 'Segnata «va bene così»: ' + (c.last_name || '') + ' ' + (c.first_name || '') + '. La trovi nella scheda «Va bene così».'
        : 'Tolto «va bene così»: la scheda torna nel suo gruppo.')
      carica()
    })
  }

  function apriSchedaIntera(c, perChi) {
    setErrore(null)
    supabase.from('customers').select('*').eq('id', c.id).single().then(function(res) {
      if (res.error || !res.data) { setErrore('Scheda non trovata: ricarica la pagina.'); return }
      if (perChi === 'fusione') setSchedaFusione(res.data)
      else setSchedaElimina(res.data)
    })
  }

  // ---------- una riga dell'elenco
  function rigaScheda(c) {
    var occupata = inCorso === c.id
    var inModifica = modifica && modifica.id === c.id
    var propostaCognome = comeNome(c.last_name)
    var propostaNome = comeNome(c.first_name)
    var maiuscolo = tuttoMaiuscolo(c.last_name) || tuttoMaiuscolo(c.first_name)
    var nomeRiempitivo = c.categoria === '3 solo cognome' && !nomeMancante(c) && String(c.last_name || '').trim() !== ''

    return (
      <div key={c.id} className={c.is_active === false
        ? 'bg-gray-50 rounded-xl border border-gray-200 p-3 opacity-80'
        : 'bg-white rounded-xl shadow-sm border border-gray-200 p-3'}>
        <div className="flex items-start gap-3">
          <div className="flex-1 min-w-0">
            <div className="flex items-center gap-2 flex-wrap">
              <Link to={'/clienti/' + c.id} className="font-semibold text-gray-900 hover:text-wine-700 break-words">
                <NomeCliente c={c} />
              </Link>
              {c.is_active === false && (
                <span className="px-2 py-0.5 rounded-full text-xs font-medium bg-gray-200 text-gray-600">Disattivata</span>
              )}
            </div>
            <div className="flex items-center gap-3 mt-0.5 text-xs text-gray-500 flex-wrap">
              {c.phone ? (
                <span className="flex items-center gap-1"><Phone size={12} />{c.phone}</span>
              ) : (
                <span className="text-gray-400">nessun telefono</span>
              )}
              <span>{ETICHETTE_ORIGINE[c.source] || c.source || ''}</span>
              {c.created_at && <span>creata il {dataBreve(c.created_at)}</span>}
            </div>
          </div>
        </div>

        {inModifica && (
          <div className="mt-3 grid grid-cols-1 sm:grid-cols-2 gap-2">
            <label className="text-xs text-gray-600">
              Cognome
              <input type="text" value={modifica.cognome}
                onChange={function(e) { var v = e.target.value; setModifica(function(m) { return { id: m.id, nome: m.nome, cognome: v } }) }}
                className="mt-1 w-full px-3 py-2 border border-gray-300 rounded-lg text-base" />
            </label>
            <label className="text-xs text-gray-600">
              Nome (si può lasciare vuoto)
              <input type="text" value={modifica.nome}
                onChange={function(e) { var v = e.target.value; setModifica(function(m) { return { id: m.id, nome: v, cognome: m.cognome } }) }}
                className="mt-1 w-full px-3 py-2 border border-gray-300 rounded-lg text-base" />
            </label>
            <div className="sm:col-span-2 flex gap-2">
              <button type="button" disabled={occupata}
                onClick={function() { scriviNome(c, modifica.nome, modifica.cognome, 'Nome corretto.') }}
                className="flex items-center gap-1 px-4 py-2 bg-wine-700 text-white rounded-lg text-sm font-medium hover:bg-wine-800 disabled:opacity-50">
                <Check size={16} /> Salva
              </button>
              <button type="button" onClick={function() { setModifica(null) }}
                className="px-4 py-2 border border-gray-300 rounded-lg text-sm hover:bg-gray-50">
                Annulla
              </button>
            </div>
          </div>
        )}

        {puoAgire && !inModifica && (
          <div className="mt-2 flex flex-wrap gap-2">
            {puoScrivereScheda && (
              <button type="button" disabled={occupata}
                onClick={function() { setErrore(null); setModifica({ id: c.id, nome: c.first_name || '', cognome: c.last_name || '' }) }}
                className="flex items-center gap-1 px-3 py-1.5 border border-gray-300 rounded-lg text-sm hover:bg-gray-50 disabled:opacity-50">
                <Pencil size={14} /> Correggi
              </button>
            )}
            {puoScrivereScheda && maiuscolo && (
              <button type="button" disabled={occupata}
                onClick={function() { scriviNome(c, propostaNome, propostaCognome, 'Maiuscole sistemate: ' + propostaCognome + ' ' + propostaNome + '.') }}
                className="px-3 py-1.5 border border-wine-300 text-wine-700 rounded-lg text-sm hover:bg-wine-50 disabled:opacity-50">
                {'→ ' + (propostaCognome + ' ' + propostaNome).trim()}
              </button>
            )}
            {puoScrivereScheda && nomeRiempitivo && (
              <button type="button" disabled={occupata}
                onClick={function() { scriviNome(c, '', c.last_name, 'Nome svuotato: la scheda mostra «' + TESTO_NOME_MANCANTE + '».') }}
                className="px-3 py-1.5 border border-gray-300 rounded-lg text-sm hover:bg-gray-50 disabled:opacity-50">
                Svuota il nome
              </button>
            )}
            <button type="button" disabled={occupata}
              onClick={function() { segnaVaBene(c, true) }}
              className="flex items-center gap-1 px-3 py-1.5 border border-green-300 text-green-700 rounded-lg text-sm hover:bg-green-50 disabled:opacity-50">
              <Check size={14} /> Va bene così
            </button>
            <button type="button" disabled={occupata}
              onClick={function() { apriSchedaIntera(c, 'fusione') }}
              className="flex items-center gap-1 px-3 py-1.5 border border-gray-300 rounded-lg text-sm hover:bg-gray-50 disabled:opacity-50">
              <Users size={14} /> Unisci…
            </button>
            <button type="button" disabled={occupata}
              onClick={function() { apriSchedaIntera(c, 'elimina') }}
              className="flex items-center gap-1 px-3 py-1.5 border border-red-300 text-red-600 rounded-lg text-sm hover:bg-red-50 disabled:opacity-50">
              <Trash2 size={14} /> Elimina…
            </button>
          </div>
        )}
      </div>
    )
  }

  // ---------- il gruppo «stesso nome»: schede raccolte per omonimi
  function elencoOmonimi(elenco) {
    var ordine = []
    var mappa = {}
    for (var i = 0; i < elenco.length; i++) {
      var k = elenco[i].omonimi || elenco[i].id
      if (!mappa[k]) { mappa[k] = []; ordine.push(k) }
      mappa[k].push(elenco[i])
    }
    return ordine.map(function(k) {
      return (
        <div key={k} className="border-l-4 border-amber-300 pl-3 space-y-2">
          <p className="text-xs text-amber-700 font-medium">{mappa[k].length + ' schede con questo nome'}</p>
          {mappa[k].map(rigaScheda)}
        </div>
      )
    })
  }

  var gruppoScelto = null
  for (var g = 0; g < GRUPPI.length; g++) { if (GRUPPI[g].k === gruppo) gruppoScelto = GRUPPI[g] }
  var elenco = gruppo === VA_BENE ? [] : filtra(righe.filter(function(c) { return c.categoria === gruppo }))
  var elencoSegnate = gruppo === VA_BENE ? filtra(segnate) : []

  return (
    <div className="p-4 lg:p-6 max-w-5xl mx-auto">
      <div className="mb-4">
        <h1 className="text-2xl font-bold text-gray-900 flex items-center gap-2">
          <AlertTriangle className="text-amber-500" size={24} />
          Nomi sospetti
        </h1>
        <p className="text-sm text-gray-500 mt-1">
          {caricando
            ? 'Caricamento…'
            : righe.length + ' schede clienti da guardare. Il nome che non si conosce si lascia vuoto: la scheda mostra «' + TESTO_NOME_MANCANTE + '».'}
        </p>
        {!puoAgire && (
          <p className="text-sm text-gray-500 mt-1">Puoi solo guardare: per sistemare le schede serve il permesso «Nomi sospetti» in modifica.</p>
        )}
      </div>

      <div className="flex flex-wrap gap-2 mb-3">
        {GRUPPI.map(function(gr) {
          var attivo = gruppo === gr.k
          return (
            <button key={gr.k} type="button"
              onClick={function() { setGruppo(gr.k); setModifica(null); setMessaggio(null); setErrore(null) }}
              className={attivo
                ? 'px-3 py-2 rounded-lg text-sm font-medium bg-wine-700 text-white'
                : 'px-3 py-2 rounded-lg text-sm font-medium bg-white border border-gray-300 text-gray-700 hover:bg-gray-50'}>
              {gr.titolo + ' (' + conteggio(gr.k) + ')'}
            </button>
          )
        })}
        <button type="button"
          onClick={function() { setGruppo(VA_BENE); setModifica(null); setMessaggio(null); setErrore(null) }}
          className={gruppo === VA_BENE
            ? 'px-3 py-2 rounded-lg text-sm font-medium bg-green-700 text-white'
            : 'px-3 py-2 rounded-lg text-sm font-medium bg-white border border-green-300 text-green-700 hover:bg-green-50'}>
          {'Va bene così (' + segnate.length + ')'}
        </button>
      </div>

      <div className="relative mb-3">
        <Search className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-400" size={18} />
        <input type="text" value={cerca}
          onChange={function(e) { setCerca(e.target.value) }}
          placeholder="Cerca per cognome, nome o telefono"
          className="w-full pl-10 pr-4 py-2.5 border border-gray-200 rounded-lg text-base focus:outline-none focus:ring-2 focus:ring-wine-500" />
      </div>

      {messaggio && (
        <div className="mb-3 p-3 rounded-lg bg-green-50 border border-green-200 text-sm text-green-800 flex items-start gap-2">
          <Check size={16} className="mt-0.5 flex-shrink-0" />
          <span className="flex-1">{messaggio}</span>
          <button type="button" onClick={function() { setMessaggio(null) }} className="p-0.5"><X size={14} /></button>
        </div>
      )}
      {errore && (
        <div className="mb-3 p-3 rounded-lg bg-red-50 border border-red-200 text-sm text-red-700 flex items-start gap-2">
          <AlertTriangle size={16} className="mt-0.5 flex-shrink-0" />
          <span className="flex-1">{errore}</span>
          <button type="button" onClick={function() { setErrore(null) }} className="p-0.5"><X size={14} /></button>
        </div>
      )}
      {erroreCarico && (
        <div className="mb-3 p-3 rounded-lg bg-red-50 border border-red-200 text-sm text-red-700">{erroreCarico}</div>
      )}

      {gruppoScelto && (
        <p className="text-sm text-gray-600 mb-3">{gruppoScelto.spiega}</p>
      )}

      {gruppo !== VA_BENE && !caricando && elenco.length === 0 && (
        <div className="bg-white rounded-xl border border-gray-200 p-8 text-center text-gray-500">
          Nessuna scheda in questo gruppo{cerca.trim() !== '' ? ' con questa ricerca' : ''}.
        </div>
      )}

      {gruppo !== VA_BENE && (
        <div className="space-y-2">
          {gruppo === '5 stesso nome' ? elencoOmonimi(elenco) : elenco.map(rigaScheda)}
        </div>
      )}

      {gruppo === VA_BENE && (
        <div className="space-y-2">
          <p className="text-sm text-gray-600 mb-1">
            Schede segnate «va bene così». Escono dall'elenco finché nome e cognome restano questi: se qualcuno li cambia, tornano nel loro gruppo da sole.
          </p>
          {elencoSegnate.length === 0 && (
            <div className="bg-white rounded-xl border border-gray-200 p-8 text-center text-gray-500">Nessuna scheda segnata.</div>
          )}
          {elencoSegnate.map(function(c) {
            return (
              <div key={c.id} className="bg-white rounded-xl shadow-sm border border-gray-200 p-3 flex items-center gap-3">
                <div className="flex-1 min-w-0">
                  <Link to={'/clienti/' + c.id} className="font-semibold text-gray-900 hover:text-wine-700 break-words">
                    <NomeCliente c={c} />
                  </Link>
                  <p className="text-xs text-gray-500 mt-0.5">
                    {'Segnata da ' + (c.nome_ok_da_nome || '—') + ' il ' + dataBreve(c.nome_ok_il)}
                    {c.phone ? ' · ' + c.phone : ''}
                  </p>
                </div>
                {puoAgire && (
                  <button type="button" disabled={inCorso === c.id}
                    onClick={function() { segnaVaBene(c, false) }}
                    className="flex items-center gap-1 px-3 py-1.5 border border-gray-300 rounded-lg text-sm hover:bg-gray-50 disabled:opacity-50">
                    <Undo2 size={14} /> Togli
                  </button>
                )}
              </div>
            )
          })}
        </div>
      )}

      <FusioneClienti
        open={schedaFusione !== null}
        scheda={schedaFusione}
        onClose={function() { setSchedaFusione(null) }}
        onFatto={function() { setSchedaFusione(null); avvisa('Schede unite.'); carica() }} />

      <EliminaCliente
        open={schedaElimina !== null}
        scheda={schedaElimina}
        onClose={function() { setSchedaElimina(null) }}
        onFatto={function(esito) {
          setSchedaElimina(null)
          avvisa(esito === 'eliminata' ? 'Scheda eliminata.' : 'Scheda eliminata: prenotazioni ed eventi spostati sulla scheda scelta.')
          carica()
        }}
        onApriFusione={function() { var s = schedaElimina; setSchedaElimina(null); setSchedaFusione(s) }} />

      <div className="h-8" />
    </div>
  )
}
