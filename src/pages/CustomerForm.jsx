import { useState, useEffect } from 'react'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { ArrowLeft, Save, AlertTriangle } from 'lucide-react'
import { supabase } from '../lib/supabase'
import AllergeniEditor, { validaAllergeni, salvaAllergeni, campiConsensoSalute } from '../components/AllergeniEditor'
import ComparazioneClienti, { cercaCandidatiForti } from '../components/ComparazioneClienti'
import AvvisiNomeCliente, { correggiMaiuscole } from '../components/AvvisiNomeCliente'

// ============================================================
// NOTA SULLO STILE DI QUESTO FILE
// Il corpo originale usa const e arrow function. Le parti aggiunte per
// la comparazione (8-bis fase 2) seguono le convenzioni del progetto —
// var e function — senza riscrivere il resto: riscrivere 500 righe che
// funzionano per uniformarle avrebbe introdotto rischio senza dare
// niente in cambio.
// ============================================================

// NOME FACOLTATIVO (30/11/2026, migrazione 71): il nome che non si
// conosce si lascia vuoto (regola 61) e si salva come testo vuoto; il
// cognome resta obbligatorio. Sotto i due campi, AvvisiNomeCliente:
// nome vuoto, tutto maiuscolo (in creazione si corregge da solo al
// salvataggio, salvo «Lascia in maiuscolo»; in modifica si propone e
// basta) e schede già esistenti con lo stesso nome.

// RITORNO (12/11/2026): chi apre il modulo da un'altra pagina passa
// ?ritorno=<percorso>. Oggi lo usa solo la scheda di un evento
// («+ Nuovo cliente»): registrato il cliente, si torna all'evento con
// ?cliente=<id> e la scheda lo sceglie da sola. Si accetta SOLO un
// percorso interno che comincia con /eventi/: un indirizzo qualunque
// nel parametro non porta da nessuna parte.
function ritornoValido(r) {
  if (!r) return null
  if (r.indexOf('/eventi/') !== 0) return null
  if (r.indexOf('//') >= 0 || r.indexOf('?') >= 0) return null
  return r
}

function CustomerForm() {
  const { id } = useParams()
  const navigate = useNavigate()
  const isEditing = Boolean(id)
  var [parametri] = useSearchParams()
  var ritorno = isEditing ? null : ritornoValido(parametri.get('ritorno'))

  function indietro() {
    if (ritorno) navigate(ritorno)
    else navigate(-1)
  }

  const [loading, setLoading] = useState(false)
  const [saving, setSaving] = useState(false)
  const [allergens, setAllergens] = useState([])

  // Dati del form
  const [formData, setFormData] = useState({
    first_name: '',
    last_name: '',
    phone: '',
    email: '',
    address: '',
    city: '',
    province: '',
    zip_code: '',
    country: 'Italia',
    notes: '',
    category: 'standard',
    source: 'manual',
  })

  // Allergeni selezionati: { allergen_id: { selected: bool, severity: string, notes: string } }
  const [selectedAllergens, setSelectedAllergens] = useState({})

  // Consensi GDPR
  const [consents, setConsents] = useState({
    data_processing: false,
    health_data: false,
    marketing: false,
  })

  // Canali marketing selezionati
  const [canaliMarketing, setCanaliMarketing] = useState({
    email: false,
    sms: false,
    telefono: false,
    whatsapp: false,
  })

  // Allergie/intolleranze in testo libero (aggiuntive rispetto agli allergeni strutturati)
  const [allergieLibere, setAllergieLibere] = useState('')

  // Note interne (solo staff)
  const [noteInterne, setNoteInterne] = useState('')

  // 8-bis fase 2 — comparazione N a 1. Stessa regola e stesso pannello
  // della creazione rapida dentro le prenotazioni: una copia sola.
  var [showComparazione, setShowComparazione] = useState(false)
  var [candidati, setCandidati] = useState([])

  // Tutto maiuscolo: in creazione si corregge al salvataggio (false),
  // in modifica si lascia com'è finché l'operatore non sceglie (true).
  var [lasciaMaiuscolo, setLasciaMaiuscolo] = useState(isEditing)

  // Carica la lista allergeni al mount
  useEffect(() => {
    loadAllergens()
    if (isEditing) {
      loadCustomer()
    }
  }, [id])

  async function loadAllergens() {
    const { data, error } = await supabase
      .from('allergens')
      .select('*')
      .order('id')

    if (error) {
      console.error('Errore caricamento allergeni:', error)
      return
    }
    setAllergens(data)
  }

  async function loadCustomer() {
    setLoading(true)
    try {
      // Carica dati cliente
      const { data: customer, error: customerError } = await supabase
        .from('customers')
        .select('*')
        .eq('id', id)
        .single()

      if (customerError) throw customerError

      setFormData({
        first_name: customer.first_name || '',
        last_name: customer.last_name || '',
        phone: customer.phone || '',
        email: customer.email || '',
        address: customer.address || '',
        city: customer.city || '',
        province: customer.province || '',
        zip_code: customer.zip_code || '',
        country: customer.country || 'Italia',
        notes: customer.notes || '',
        category: customer.category || 'standard',
        source: customer.source || 'manual',
      })

      // Carica campi aggiuntivi
      setAllergieLibere(customer.allergie_cliente || '')
      setNoteInterne(customer.note_interne || '')
      if (customer.canali_marketing && Array.isArray(customer.canali_marketing)) {
        const canali = { email: false, sms: false, telefono: false, whatsapp: false }
        customer.canali_marketing.forEach(c => { if (canali.hasOwnProperty(c)) canali[c] = true })
        setCanaliMarketing(canali)
      }

      // Carica allergeni del cliente
      const { data: customerAllergens, error: allergensError } = await supabase
        .from('customer_allergens')
        .select('*')
        .eq('customer_id', id)

      if (allergensError) throw allergensError

      const selected = {}
      customerAllergens.forEach(ca => {
        selected[ca.allergen_id] = {
          selected: true,
          severity: ca.severity,
          notes: ca.notes || '',
        }
      })
      setSelectedAllergens(selected)

      // Carica consensi
      const { data: gdprData, error: gdprError } = await supabase
        .from('gdpr_consents')
        .select('*')
        .eq('customer_id', id)

      if (gdprError) throw gdprError

      const loadedConsents = { data_processing: false, health_data: false, marketing: false }
      gdprData.forEach(c => {
        if (loadedConsents.hasOwnProperty(c.consent_type)) {
          loadedConsents[c.consent_type] = c.granted
        }
      })
      setConsents(loadedConsents)

    } catch (error) {
      console.error('Errore caricamento cliente:', error)
      alert('Errore nel caricamento del cliente.')
      navigate('/clienti')
    } finally {
      setLoading(false)
    }
  }

  function handleInputChange(e) {
    const { name, value } = e.target
    setFormData(prev => ({ ...prev, [name]: value }))
  }

  async function handleSubmit(e) {
    e.preventDefault()

    // Validazione base
    // Il cognome è obbligatorio; il nome si può lasciare vuoto
    // (migrazione 71).
    if (!formData.last_name.trim()) {
      alert('Il cognome è obbligatorio. Il nome si può lasciare vuoto se non lo conosci.')
      return
    }

    // ⚠️ Qui c'era un BLOCCO: senza telefono ne email il salvataggio si
    // fermava. Non si ferma piu'. Un cliente senza contatti e' legittimo
    // — nello specchio di Hotel in Cloud ce ne sono 60, e sono persone
    // che dormono qui — ma e' anche un cliente che al ritorno nessuno
    // potra' riconoscere. Questo va DETTO, non impedito: l'avviso e'
    // sotto i campi contatto e resta visibile mentre si scrive.

    if (!consents.data_processing) {
      alert('Il consenso al trattamento dati è obbligatorio per registrare il cliente.')
      return
    }

    // Regola sul consenso sanitario: UNA copia sola, in AllergeniEditor.
    const erroreAllergeni = validaAllergeni(selectedAllergens, consents.health_data)
    if (erroreAllergeni) {
      alert(erroreAllergeni)
      return
    }

    // Prima di scrivere: questa persona e' gia' in archivio?
    // Se non c'e' nessun candidato forte non compare niente e si salva
    // dritto. In modifica, la scheda non propone se stessa.
    setSaving(true)
    var trovati = await cercaCandidatiForti(
      supabase,
      {
        first_name: formData.first_name.trim(),
        last_name: formData.last_name.trim(),
        phone: formData.phone.trim(),
        email: formData.email.trim()
      },
      null,
      isEditing ? id : null
    )
    if (trovati.length > 0) {
      setSaving(false)
      setCandidati(trovati)
      setShowComparazione(true)
      return
    }

    await eseguiSalvataggio()
  }

  // La scrittura vera. Ci si arriva o senza aver visto niente, oppure
  // dopo che l'operatore ha guardato i candidati e ha scelto di creare
  // comunque una scheda nuova.
  async function eseguiSalvataggio() {
    setSaving(true)
    try {
      // Prepara i dati (campi vuoti → null per evitare errori di unicità)
      const canaliSelezionati = Object.entries(canaliMarketing)
        .filter(([_, v]) => v)
        .map(([k]) => k)

      const customerData = {
        ...formData,
        first_name: correggiMaiuscole(formData.first_name, lasciaMaiuscolo),
        last_name: correggiMaiuscole(formData.last_name, lasciaMaiuscolo),
        phone: formData.phone.trim() || null,
        email: formData.email.trim() || null,
        allergie_cliente: allergieLibere.trim() || null,
        note_interne: noteInterne.trim() || null,
        canali_marketing: canaliSelezionati.length > 0 ? canaliSelezionati : null,
        // Aggiorna i flag consenso nella tabella customers per accesso rapido
        consenso_privacy: consents.data_processing,
        consenso_privacy_data: consents.data_processing ? new Date().toISOString() : null,
        ...campiConsensoSalute(consents.health_data),
        consenso_marketing: consents.marketing,
        consenso_marketing_data: consents.marketing ? new Date().toISOString() : null,
      }

      let customerId = id

      if (isEditing) {
        // Aggiorna cliente esistente
        const { error } = await supabase
          .from('customers')
          .update(customerData)
          .eq('id', id)

        if (error) {
          // ⚠️ Il controllo sul codice 23505 viveva qui ed e' stato
          // tolto: dalla migrazione 48 i vincoli unique_email e
          // unique_phone non esistono piu', quindi quell'errore non puo'
          // piu' arrivare da un doppione. Il doppione si intercetta
          // prima, con la comparazione.
          throw error
        }
      } else {
        // Crea nuovo cliente
        const { data, error } = await supabase
          .from('customers')
          .insert(customerData)
          .select()
          .single()

        if (error) {
          throw error
        }
        customerId = data.id
      }

      // Scrittura allergeni: UNA copia sola, in AllergeniEditor.
      const esitoAllergeni = await salvaAllergeni(supabase, customerId, selectedAllergens)
      if (esitoAllergeni.error) throw esitoAllergeni.error

      // Gestione consensi GDPR
      for (const [consentType, granted] of Object.entries(consents)) {
        const { error: consentError } = await supabase
          .from('gdpr_consents')
          .upsert(
            {
              customer_id: customerId,
              consent_type: consentType,
              granted,
              granted_at: granted ? new Date().toISOString() : null,
              method: 'digital',
            },
            { onConflict: 'customer_id,consent_type' }
          )

        if (consentError) throw consentError
      }

      if (ritorno) navigate(ritorno + '?cliente=' + customerId)
      else navigate(`/clienti/${customerId}`)
    } catch (error) {
      console.error('Errore salvataggio:', error)
      alert('Errore nel salvataggio. Riprova.')
    } finally {
      setSaving(false)
    }
  }

  if (loading) {
    return (
      <div className="flex items-center justify-center h-64">
        <div className="text-gray-500 text-lg">Caricamento...</div>
      </div>
    )
  }

  return (
    <div className="max-w-3xl mx-auto">
      {/* Intestazione */}
      <div className="flex items-center gap-4 mb-6">
        <button
          onClick={indietro}
          className="p-2 rounded-lg hover:bg-gray-100 transition-colors"
        >
          <ArrowLeft size={24} />
        </button>
        <h1 className="text-2xl font-bold text-gray-900">
          {isEditing ? 'Modifica Cliente' : 'Nuovo Cliente'}
        </h1>
      </div>

      {ritorno && (
        <div className="mb-6 p-3 bg-yellow-50 border border-yellow-300 rounded-lg text-sm text-yellow-900">
          Stai registrando il cliente per un evento: dopo «Registra Cliente» torni all'evento con il cliente gia' scelto
          e tutto quello che avevi scritto. «Annulla» torna all'evento senza cliente.
        </div>
      )}

      <form onSubmit={handleSubmit} className="space-y-6">
        {/* Dati anagrafici */}
        <div className="bg-white rounded-xl shadow-sm border border-gray-200 p-6">
          <h2 className="text-lg font-semibold text-gray-900 mb-4">Dati Anagrafici</h2>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">
                Nome <span className="text-gray-400 font-normal">(se non lo conosci, lascialo vuoto)</span>
              </label>
              <input
                type="text"
                name="first_name"
                value={formData.first_name}
                onChange={handleInputChange}
                className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base"
                placeholder="Mario"
              />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">
                Cognome <span className="text-red-500">*</span>
              </label>
              <input
                type="text"
                name="last_name"
                value={formData.last_name}
                onChange={handleInputChange}
                required
                className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base"
                placeholder="Rossi"
              />
            </div>
            <div className="sm:col-span-2">
              <AvvisiNomeCliente
                nome={formData.first_name}
                cognome={formData.last_name}
                lasciaMaiuscolo={lasciaMaiuscolo}
                onLasciaMaiuscolo={setLasciaMaiuscolo}
                escludiId={isEditing ? id : null}
                conLink={true} />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">
                Telefono
              </label>
              <input
                type="tel"
                name="phone"
                value={formData.phone}
                onChange={handleInputChange}
                className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base"
                placeholder="+39 333 1234567"
              />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">
                Email
              </label>
              <input
                type="email"
                name="email"
                value={formData.email}
                onChange={handleInputChange}
                className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base"
                placeholder="mario.rossi@email.com"
              />
            </div>
          </div>

          {/* Avviso, non blocco: prima il salvataggio si fermava qui.
              Un cliente senza contatti si puo' registrare — ma nessuno
              potra' riconoscerlo quando tornera'. */}
          {formData.phone.trim() === '' && formData.email.trim() === '' && (
            <div className="mt-3 p-3 bg-amber-50 border border-amber-200 rounded-lg text-sm text-amber-800">
              Senza telefono ne email questa scheda si puo salvare lo stesso, ma alla
              prossima visita non sara riconoscibile e nascera un doppione.
            </div>
          )}

          <div className="mt-4">
            <label className="block text-sm font-medium text-gray-700 mb-1">
              Categoria
            </label>
            <select
              name="category"
              value={formData.category}
              onChange={handleInputChange}
              className="w-full sm:w-auto px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 bg-white text-base"
            >
              <option value="standard">Standard</option>
              <option value="vip">VIP</option>
              <option value="press">Stampa</option>
              <option value="business">Business</option>
              <option value="hotel_guest">Ospite Hotel</option>
            </select>
          </div>

          <div className="mt-4">
            <label className="block text-sm font-medium text-gray-700 mb-1">
              Note
            </label>
            <textarea
              name="notes"
              value={formData.notes}
              onChange={handleInputChange}
              rows={3}
              className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base"
              placeholder="Note libere sul cliente (preferenze, occasioni speciali, ecc.)"
            />
          </div>
        </div>

        {/* Indirizzo (collassabile) */}
        <details className="bg-white rounded-xl shadow-sm border border-gray-200">
          <summary className="p-6 cursor-pointer text-lg font-semibold text-gray-900 hover:text-wine-700">
            Indirizzo (opzionale)
          </summary>
          <div className="px-6 pb-6 grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div className="sm:col-span-2">
              <label className="block text-sm font-medium text-gray-700 mb-1">Indirizzo</label>
              <input
                type="text"
                name="address"
                value={formData.address}
                onChange={handleInputChange}
                className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base"
                placeholder="Via Roma 1"
              />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Città</label>
              <input
                type="text"
                name="city"
                value={formData.city}
                onChange={handleInputChange}
                className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base"
              />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Provincia</label>
              <input
                type="text"
                name="province"
                value={formData.province}
                onChange={handleInputChange}
                className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base"
                maxLength={2}
                placeholder="CE"
              />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">CAP</label>
              <input
                type="text"
                name="zip_code"
                value={formData.zip_code}
                onChange={handleInputChange}
                className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base"
                maxLength={5}
              />
            </div>
          </div>
        </details>

        {/* Allergeni: componente condiviso con la modale di ReservationForm */}
        <AllergeniEditor
          allergens={allergens}
          selected={selectedAllergens}
          onSelectedChange={setSelectedAllergens}
          testoLibero={allergieLibere}
          onTestoLiberoChange={setAllergieLibere}
          consensoSalute={consents.health_data}
        />

        {/* Consensi GDPR */}
        <div className="bg-white rounded-xl shadow-sm border border-gray-200 p-6">
          <h2 className="text-lg font-semibold text-gray-900 mb-4">Consensi Privacy (GDPR)</h2>

          <div className="space-y-4">
            <label className="flex items-start gap-3 cursor-pointer">
              <input
                type="checkbox"
                checked={consents.data_processing}
                onChange={(e) => setConsents(prev => ({ ...prev, data_processing: e.target.checked }))}
                className="w-5 h-5 mt-0.5 rounded border-gray-300 text-wine-600 focus:ring-wine-500"
              />
              <div>
                <span className="font-medium text-gray-900">
                  Trattamento dati personali <span className="text-red-500">*</span>
                </span>
                <p className="text-sm text-gray-500">
                  Consenso al trattamento dei dati personali ai sensi del GDPR (obbligatorio)
                </p>
              </div>
            </label>

            <label className="flex items-start gap-3 cursor-pointer">
              <input
                type="checkbox"
                checked={consents.health_data}
                onChange={(e) => setConsents(prev => ({ ...prev, health_data: e.target.checked }))}
                className="w-5 h-5 mt-0.5 rounded border-gray-300 text-wine-600 focus:ring-wine-500"
              />
              <div>
                <span className="font-medium text-gray-900">
                  Dati sulla salute {Object.keys(selectedAllergens).length > 0 && <span className="text-red-500">*</span>}
                </span>
                <p className="text-sm text-gray-500">
                  Consenso al trattamento dei dati relativi ad allergie e intolleranze (art. 9 GDPR)
                </p>
              </div>
            </label>

            <label className="flex items-start gap-3 cursor-pointer">
              <input
                type="checkbox"
                checked={consents.marketing}
                onChange={(e) => setConsents(prev => ({ ...prev, marketing: e.target.checked }))}
                className="w-5 h-5 mt-0.5 rounded border-gray-300 text-wine-600 focus:ring-wine-500"
              />
              <div>
                <span className="font-medium text-gray-900">Comunicazioni commerciali</span>
                <p className="text-sm text-gray-500">
                  Consenso all'invio di comunicazioni promozionali e newsletter (facoltativo)
                </p>
              </div>
            </label>

            {/* Canali marketing — visibili solo se marketing spuntato */}
            {consents.marketing && (
              <div className="ml-8 mt-2 p-4 bg-blue-50 border border-blue-200 rounded-lg">
                <p className="text-sm font-medium text-blue-800 mb-3">Canali preferiti per le comunicazioni:</p>
                <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
                  {[
                    { key: 'email', label: '✉️ Email' },
                    { key: 'sms', label: '💬 SMS' },
                    { key: 'telefono', label: '📞 Telefono' },
                    { key: 'whatsapp', label: '📱 WhatsApp' },
                  ].map(({ key, label }) => (
                    <label key={key} className="flex items-center gap-2 cursor-pointer">
                      <input
                        type="checkbox"
                        checked={canaliMarketing[key]}
                        onChange={(e) => setCanaliMarketing(prev => ({ ...prev, [key]: e.target.checked }))}
                        className="w-4 h-4 rounded border-gray-300 text-blue-600 focus:ring-blue-500"
                      />
                      <span className="text-sm text-gray-700">{label}</span>
                    </label>
                  ))}
                </div>
              </div>
            )}
          </div>
        </div>

        {/* Note interne staff */}
        <div className="bg-gray-50 rounded-xl shadow-sm border border-gray-200 p-6">
          <h2 className="text-lg font-semibold text-gray-900 mb-2">Note interne</h2>
          <p className="text-sm text-gray-500 mb-3">
            Visibili solo al personale. Non condivise con il cliente.
          </p>
          <textarea
            value={noteInterne}
            onChange={(e) => setNoteInterne(e.target.value)}
            rows={3}
            className="w-full px-4 py-3 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-wine-500 text-base bg-white"
            placeholder="es. cliente difficile, preferisce tavolo finestra, festeggia compleanno ogni anno..."
          />
        </div>

        {/* Pulsanti azione */}
        <div className="flex flex-col sm:flex-row gap-3 pb-8">
          <button
            type="submit"
            disabled={saving}
            className="flex-1 flex items-center justify-center gap-2 bg-wine-700 text-white px-6 py-4 rounded-xl hover:bg-wine-800 transition-colors font-medium shadow-sm disabled:opacity-50 disabled:cursor-not-allowed text-base"
          >
            <Save size={20} />
            <span>{saving ? 'Salvataggio...' : (isEditing ? 'Salva Modifiche' : 'Registra Cliente')}</span>
          </button>
          <button
            type="button"
            onClick={indietro}
            className="px-6 py-4 border border-gray-300 rounded-xl hover:bg-gray-50 transition-colors font-medium text-gray-700 text-base"
          >
            Annulla
          </button>
        </div>
      </form>

      <ComparazioneClienti
        open={showComparazione}
        dati={{
          first_name: formData.first_name,
          last_name: formData.last_name,
          phone: formData.phone,
          email: formData.email
        }}
        candidati={candidati}
        salvando={saving}
        onUsa={function(candidato) {
          // Qui non si sta prendendo una prenotazione: si sta compilando
          // l'anagrafica. La cosa utile e' portare l'operatore SULLA
          // scheda che gia' esiste, non selezionarla per qualcos altro.
          setShowComparazione(false)
          setCandidati([])
          // Arrivando da un evento, «usa questa scheda» vuol dire proprio
          // sceglierla per l'evento: si torna la' con quel cliente.
          if (ritorno) navigate(ritorno + '?cliente=' + candidato.customer_id)
          else navigate('/clienti/' + candidato.customer_id)
        }}
        onCreaComunque={function() {
          setShowComparazione(false)
          setCandidati([])
          eseguiSalvataggio()
        }}
        onAnnulla={function() {
          setShowComparazione(false)
          setCandidati([])
          setSaving(false)
        }}
      />
    </div>
  )
}

export default CustomerForm
