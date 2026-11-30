import { useState, useEffect, useRef } from 'react'
import { Link } from 'react-router-dom'
import { AlertTriangle } from 'lucide-react'
import { supabase } from '../lib/supabase'
import { tuttoMaiuscolo, comeNome, TESTO_NOME_MANCANTE } from '../lib/nomiClienti'

// ============================================================
// AVVISI SUL NOME, mentre si crea un cliente — migrazione 71 (30/11/2026)
//
// Una copia sola (regola 31), montata in DUE porte:
//   - CustomerForm, creazione completa;
//   - ReservationForm, creazione rapida dentro la prenotazione.
//
// Tre avvisi, NESSUN blocco:
//   1. nome vuoto → «si salva come (nome da aggiungere)»: è permesso
//      (regola 61), il cognome invece resta obbligatorio;
//   2. tutto maiuscolo → al salvataggio diventa «Mario Rossi»; il
//      pulsante «Lascia in maiuscolo» lo evita (decisione del 30/11).
//      La correzione la fa la porta, con correggiMaiuscole() qui sotto;
//   3. stesso nome e cognome di schede già in archivio → riga gialla con
//      le schede (telefono compreso, per distinguere gli omonimi).
//      La regola è quella del database (hic_candidati_cliente): qui si
//      mostra e basta. Il confronto completo con telefono ed email resta
//      ComparazioneClienti, al momento di salvare.
//
// props:
//   nome, cognome     il testo digitato
//   lasciaMaiuscolo   bool, scelto dall'operatore
//   onLasciaMaiuscolo function(bool)
//   escludiId         la scheda che si sta modificando (o null)
//   conLink           true = le schede trovate si aprono (pagina
//                     clienti); false nella finestra della prenotazione,
//                     dove uscire farebbe perdere la prenotazione
// ============================================================

// La correzione al salvataggio: una copia sola per le due porte.
export function correggiMaiuscole(testo, lascia) {
  var t = String(testo || '').trim()
  if (lascia) return t
  return tuttoMaiuscolo(t) ? comeNome(t) : t
}

export default function AvvisiNomeCliente(props) {
  var [omonimi, setOmonimi] = useState([])
  var ultimaRef = useRef(0)

  var nome = String(props.nome || '').trim()
  var cognome = String(props.cognome || '').trim()
  var maiuscolo = tuttoMaiuscolo(nome) || tuttoMaiuscolo(cognome)

  useEffect(function() {
    if (nome.length < 2 || cognome.length < 2) { setOmonimi([]); return }
    var mia = ultimaRef.current + 1
    ultimaRef.current = mia
    var attesa = setTimeout(function() {
      supabase.rpc('hic_candidati_cliente', {
        p_first_name: nome,
        p_last_name: cognome,
        p_phone: null,
        p_email: null,
        p_hic_customer_id: null,
        p_escludi_id: props.escludiId || null
      }).then(function(res) {
        if (mia !== ultimaRef.current) return
        if (res.error) { setOmonimi([]); return }
        setOmonimi((res.data || []).slice(0, 5))
      })
    }, 500)
    return function() { clearTimeout(attesa) }
  }, [nome, cognome, props.escludiId])

  var proposta = (comeNome(cognome) + ' ' + comeNome(nome)).trim()

  return (
    <div className="space-y-2">
      {nome === '' && cognome !== '' && (
        <p className="text-xs text-gray-500">
          {'Nome vuoto: va bene se non lo conosci. La scheda mostrerà «' + cognome + ' ' + TESTO_NOME_MANCANTE + '».'}
        </p>
      )}

      {maiuscolo && (
        <div className="p-2.5 rounded-lg bg-amber-50 border border-amber-200 text-sm text-amber-900">
          {props.lasciaMaiuscolo ? (
            <div className="flex flex-wrap items-center gap-2">
              <span>Resterà scritto tutto in maiuscolo.</span>
              <button type="button" onClick={function() { props.onLasciaMaiuscolo(false) }}
                className="px-2.5 py-1 border border-amber-300 rounded-lg text-xs font-medium hover:bg-amber-100">
                {'Correggi in «' + proposta + '»'}
              </button>
            </div>
          ) : (
            <div className="flex flex-wrap items-center gap-2">
              <span>{'Scritto tutto in maiuscolo: si salverà come «' + proposta + '».'}</span>
              <button type="button" onClick={function() { props.onLasciaMaiuscolo(true) }}
                className="px-2.5 py-1 border border-amber-300 rounded-lg text-xs font-medium hover:bg-amber-100">
                Lascia in maiuscolo
              </button>
            </div>
          )}
        </div>
      )}

      {omonimi.length > 0 && (
        <div className="p-2.5 rounded-lg bg-yellow-50 border border-yellow-300 text-sm text-yellow-900">
          <p className="flex items-center gap-1.5 font-medium">
            <AlertTriangle size={14} className="flex-shrink-0" />
            {omonimi.length === 1 ? 'C\'è già una scheda con questo nome:' : 'Ci sono già ' + omonimi.length + ' schede con questo nome:'}
          </p>
          <ul className="mt-1 space-y-0.5">
            {omonimi.map(function(o) {
              var testo = (o.last_name || '') + ' ' + (o.first_name || '') + ' · ' + (o.phone || 'nessun telefono')
              return (
                <li key={o.customer_id} className="text-xs">
                  {props.conLink
                    ? <Link to={'/clienti/' + o.customer_id} className="underline hover:text-yellow-700">{testo}</Link>
                    : <span>{testo}</span>}
                </li>
              )
            })}
          </ul>
          <p className="text-xs mt-1">Se è la stessa persona usa quella scheda; se è un omonimo, vai avanti.</p>
        </div>
      )}
    </div>
  )
}
