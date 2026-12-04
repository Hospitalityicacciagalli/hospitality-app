import { nomeCliente, nomeMancante, TESTO_NOME_MANCANTE } from '../lib/nomiClienti'

// ============================================================
// NOME CLIENTE sullo schermo — secondo commit della migrazione 71
// (04/12/2026). Mostra il nome come nomeCliente() in nomiClienti.js;
// se il nome manca, la scritta «(nome da aggiungere)» esce in grigio
// corsivo, come nella pagina Nomi sospetti (regola 61).
//
// Uso: <NomeCliente cliente={c} />  oppure  ordine="nome-cognome".
// Dove il nome finisce dentro un testo (stampe, messaggi, elenchi
// uniti con la virgola) si usa direttamente nomeCliente(): stessa
// scritta, senza il grigio.
// ============================================================

export default function NomeCliente(props) {
  var c = props.cliente
  if (!c) return null
  if (!nomeMancante(c)) return <>{nomeCliente(c, props.ordine)}</>
  var cognome = String(c.last_name || '').trim()
  return (
    <>
      {cognome !== '' ? cognome + ' ' : ''}
      <span className="text-gray-400 italic font-normal">{TESTO_NOME_MANCANTE}</span>
    </>
  )
}
