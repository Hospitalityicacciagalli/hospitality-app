import { useState, useEffect } from "react";
import { useNavigate, useParams } from "react-router-dom";
import { supabase } from "../lib/supabase";
import { useAuth } from "../lib/AuthContext";
import { cessazioneInVigore } from "../lib/contratti";
import {
  ArrowLeft, Edit, Phone, Mail, MapPin, Calendar,
  Briefcase, Clock, CheckCircle, XCircle, AlertTriangle,
  Plus, ChevronDown, ChevronUp, User, UserCheck, UserX, Archive, ArchiveRestore, Trash2
} from "lucide-react";
import ArchivioDipendente, { statoArchivio } from "../components/ArchivioDipendente";

var DAY_NAMES = ["Dom", "Lun", "Mar", "Mer", "Gio", "Ven", "Sab"];
var DAY_NAMES_FULL = ["Domenica", "Lunedì", "Martedì", "Mercoledì", "Giovedì", "Venerdì", "Sabato"];

var CONTRACT_LABELS = {
  indeterminato:  "Indeterminato",
  determinato:    "Determinato",
  stagionale:     "Stagionale",
  collaborazione: "Collaborazione"
};

var LEAVE_TYPE_LABELS = {
  ferie:    "Ferie",
  permesso: "Permesso",
  malattia: "Malattia",
  altro:    "Altro"
};

var LEAVE_STATUS_COLORS = {
  richiesta:  "bg-yellow-100 text-yellow-800",
  approvata:  "bg-green-100 text-green-800",
  rifiutata:  "bg-red-100 text-red-800"
};

var MEAL_LABELS = {
  both:   "Pranzo e Cena",
  lunch:  "Solo Pranzo",
  dinner: "Solo Cena"
};

function formatDate(d) {
  if (!d) return "—";
  return new Date(d).toLocaleDateString("it-IT", { day: "2-digit", month: "long", year: "numeric" });
}

// Data e ora, per dire quando una cessazione e' stata registrata.
function formatDateTime(ts) {
  if (!ts) return "—";
  var d = new Date(ts);
  if (isNaN(d.getTime())) return String(ts);
  return d.toLocaleDateString("it-IT", { day: "2-digit", month: "2-digit", year: "numeric" }) +
    " " + d.toLocaleTimeString("it-IT", { hour: "2-digit", minute: "2-digit" });
}

// "agosto 2026" — per dire a parole qual e' l'ultima busta paga.
var MESI_ESTESI = ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno",
  "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre"];

function meseAnnoDi(iso) {
  if (!iso) return "";
  var p = String(iso).slice(0, 10).split("-");
  if (p.length !== 3) return "";
  return MESI_ESTESI[parseInt(p[1], 10) - 1] + " " + p[0];
}

function formatDateShort(d) {
  if (!d) return "—";
  return new Date(d).toLocaleDateString("it-IT", { day: "2-digit", month: "2-digit", year: "numeric" });
}

function daysUntilExpiry(dateStr) {
  if (!dateStr) return null;
  var today = new Date();
  today.setHours(0, 0, 0, 0);
  var end = new Date(dateStr);
  return Math.round((end - today) / (1000 * 60 * 60 * 24));
}

function leaveDays(start, end) {
  if (!start || !end) return 0;
  var s = new Date(start);
  var e = new Date(end);
  return Math.round((e - s) / (1000 * 60 * 60 * 24)) + 1;
}

export default function StaffDetail() {
  var navigate = useNavigate();
  var params = useParams();
  var { canEdit, profile, isSuperAdminReale } = useAuth();

  // Alias (78) e contratti (79): solo il super admin col suo login. Serve
  // solo a MOSTRARE: agli altri il database restituisce zero righe.
  var superAdmin = isSuperAdminReale();
  var [riservati, setRiservati] = useState(null);
  var [contratti, setContratti] = useState([]);
  var [formAlias, setFormAlias] = useState(null);      // { nome, cognome } o null
  var [formContratto, setFormContratto] = useState(null); // riga in modifica o null
  var [salvandoExtra, setSalvandoExtra] = useState(false);

  var [member, setMember] = useState(null);
  var [availability, setAvailability] = useState([]);
  var [leaves, setLeaves] = useState([]);
  var [loading, setLoading] = useState(true);

  // Form nuova assenza
  var [showLeaveForm, setShowLeaveForm] = useState(false);
  var [leaveType, setLeaveType] = useState("ferie");
  var [leaveStart, setLeaveStart] = useState("");
  var [leaveEnd, setLeaveEnd] = useState("");
  var [leaveNotes, setLeaveNotes] = useState("");
  var [savingLeave, setSavingLeave] = useState(false);

  var [showPastLeaves, setShowPastLeaves] = useState(false);

  // Permesso granulare, non ruolo rigido: cosi' vale anche per chi entra
  // con l'elevazione PIN, che hasRole ignora per progetto.
  var canManage = canEdit("staff");
  var canApprove = canEdit("staff");
  // Archiviare, riattivare ed eliminare (30/10/2026): anche chi gestisce i turni.
  var canArchive = canEdit("staff") || canEdit("turni");
  var [azioneArchivio, setAzioneArchivio] = useState(null);

  useEffect(function() {
    loadMember();
  }, []);

  function loadMember() {
    setLoading(true);
    supabase
      .from("staff_members")
      .select("*, staff_departments(id, name, color)")
      .eq("id", params.id)
      .single()
      .then(function(result) {
        if (result.error) {
          alert("Dipendente non trovato");
          navigate("/staff");
          return;
        }
        setMember(result.data);
        loadAvailability();
        loadLeaves();
        setLoading(false);
      });
  }

  // Il profilo puo' arrivare dopo la scheda: si carica quando c'e'.
  useEffect(function() {
    if (!superAdmin) return;
    loadRiservati();
    loadContratti();
  }, [superAdmin]);

  function loadRiservati() {
    supabase
      .from("staff_dati_riservati")
      .select("*")
      .eq("staff_id", params.id)
      .maybeSingle()
      .then(function(result) {
        if (!result.error) setRiservati(result.data || null);
      });
  }

  function loadContratti() {
    supabase
      .from("staff_contratti")
      .select("*")
      .eq("staff_id", params.id)
      .order("inizio", { ascending: false, nullsFirst: false })
      .then(function(result) {
        if (!result.error) setContratti(result.data || []);
      });
  }

  // Metti o cambia l'Alias (migrazione 78): la prima volta i dati veri
  // passano nella riservata; dopo cambia solo il testo dell'Alias.
  function salvaAlias() {
    if (!formAlias) return;
    if (!riservati && !confirm("Da adesso la scheda mostra a tutti «" + formAlias.nome.trim() + " " + formAlias.cognome.trim() + "». Il nome vero, il codice fiscale, la nascita, l'indirizzo e l'email li vedi solo tu. L'Alias non si toglie: si può solo cambiare il testo. Procedo?")) return;
    setSalvandoExtra(true);
    supabase
      .rpc("dipendente_metti_alias", { p_staff_id: params.id, p_nome: formAlias.nome, p_cognome: formAlias.cognome })
      .then(function(result) {
        setSalvandoExtra(false);
        if (result.error) {
          alert(result.error.message);
          return;
        }
        setFormAlias(null);
        loadMember();
        loadRiservati();
      });
  }

  function nuovoContratto() {
    setFormContratto({ id: null, inizio: "", fine: "", tipo: "", qualifica: "", ore: "", protocollo: "", ferie_riportate: "0", note: "", origine: "manuale" });
  }

  function correggiContratto(c) {
    setFormContratto({
      id: c.id,
      inizio: c.inizio || "",
      fine: c.fine || "",
      tipo: c.tipo || "",
      qualifica: c.qualifica || "",
      ore: c.ore === null || c.ore === undefined ? "" : String(c.ore),
      protocollo: c.protocollo || "",
      ferie_riportate: String(c.ferie_riportate || 0),
      note: c.note || "",
      origine: c.origine
    });
  }

  function cambiaContratto(campo, valore) {
    setFormContratto(function(prev) {
      var next = {};
      for (var k in prev) next[k] = prev[k];
      next[campo] = valore;
      return next;
    });
  }

  // Il divieto di sovrapposizione e le date in ordine li controlla il
  // database (migrazione 79): qui si mostra il suo messaggio.
  function salvaContratto() {
    var f = formContratto;
    if (!f.inizio && f.origine !== "scheda") {
      alert("Scrivi la data di inizio del contratto.");
      return;
    }
    var ferie = parseFloat(String(f.ferie_riportate).replace(",", "."));
    if (isNaN(ferie) || ferie < 0) {
      alert("Le ferie riportate devono essere un numero, anche 0.");
      return;
    }
    var payload = {
      inizio: f.inizio || null,
      fine: f.fine || null,
      tipo: f.tipo || null,
      qualifica: f.qualifica.trim() || null,
      ore: f.ore ? parseInt(f.ore, 10) : null,
      protocollo: f.protocollo.trim() || null,
      ferie_riportate: ferie,
      note: f.note.trim() || null
    };
    var query;
    if (f.id) {
      query = supabase.from("staff_contratti").update(payload).eq("id", f.id);
    } else {
      payload.staff_id = params.id;
      payload.origine = "manuale";
      query = supabase.from("staff_contratti").insert(payload);
    }
    setSalvandoExtra(true);
    query.then(function(result) {
      setSalvandoExtra(false);
      if (result.error) {
        alert("Contratto non salvato: " + result.error.message);
        return;
      }
      setFormContratto(null);
      loadContratti();
    });
  }

  function eliminaContratto(c) {
    if (!confirm("Eliminare il contratto " + (c.inizio ? "dal " + formatDateShort(c.inizio) : "senza inizio") + (c.fine ? " al " + formatDateShort(c.fine) : " senza fine") + "? Stipendi, Giornate e Turni non lo conteranno più.")) return;
    supabase
      .from("staff_contratti")
      .delete()
      .eq("id", c.id)
      .then(function(result) {
        if (result.error) {
          alert("Non eliminato: " + result.error.message);
          return;
        }
        loadContratti();
      });
  }

  function loadAvailability() {
    supabase
      .from("staff_availability")
      .select("*")
      .eq("staff_id", params.id)
      .order("day_of_week")
      .then(function(result) {
        if (!result.error) setAvailability(result.data || []);
      });
  }

  function loadLeaves() {
    supabase
      .from("staff_leaves")
      .select("*")
      .eq("staff_id", params.id)
      .order("start_date", { ascending: false })
      .then(function(result) {
        if (!result.error) setLeaves(result.data || []);
      });
  }

  function submitLeave() {
    if (!leaveStart || !leaveEnd) {
      alert("Inserisci data inizio e fine.");
      return;
    }
    if (leaveEnd < leaveStart) {
      alert("La data di fine non può essere prima della data di inizio.");
      return;
    }
    setSavingLeave(true);
    supabase
      .from("staff_leaves")
      .insert({
        staff_id:   params.id,
        leave_type: leaveType,
        start_date: leaveStart,
        end_date:   leaveEnd,
        notes:      leaveNotes.trim() || null,
        status:     "richiesta"
      })
      .select()
      .then(function(result) {
        setSavingLeave(false);
        if (result.error) {
          alert("Errore: " + result.error.message);
          return;
        }
        setLeaves(function(prev) { return result.data.concat(prev); });
        setShowLeaveForm(false);
        setLeaveType("ferie");
        setLeaveStart("");
        setLeaveEnd("");
        setLeaveNotes("");
      });
  }

  function approveLeave(leaveId) {
    supabase
      .from("staff_leaves")
      .update({ status: "approvata", approved_by: profile.id, approved_at: new Date().toISOString() })
      .eq("id", leaveId)
      .then(function(result) {
        if (result.error) { alert("Errore: " + result.error.message); return; }
        loadLeaves();
      });
  }

  function rejectLeave(leaveId) {
    var note = prompt("Motivo del rifiuto (opzionale):");
    supabase
      .from("staff_leaves")
      .update({ status: "rifiutata", rejection_note: note || null })
      .eq("id", leaveId)
      .then(function(result) {
        if (result.error) { alert("Errore: " + result.error.message); return; }
        loadLeaves();
      });
  }

  if (loading) {
    return (
      <div className="flex items-center justify-center h-64">
        <div className="text-wine-600">Caricamento...</div>
      </div>
    );
  }

  if (!member) return null;

  var days = daysUntilExpiry(member.contract_end_date);
  var contractExpiring = days !== null && days >= 0 && days <= 60;
  var contractExpired  = days !== null && days < 0;

  var today = new Date().toISOString().split("T")[0];
  var upcomingLeaves = leaves.filter(function(l) { return l.end_date >= today; });
  var pastLeaves     = leaves.filter(function(l) { return l.end_date < today; });

  return (
    <div className="max-w-4xl mx-auto">

      {/* Header */}
      <div className="flex items-center gap-3 mb-6">
        <button
          onClick={function() { navigate("/staff"); }}
          className="p-2 hover:bg-gray-100 rounded-lg transition-colors"
        >
          <ArrowLeft size={20} className="text-gray-600" />
        </button>
        <div className="flex-1 flex items-center gap-4">
          <div
            className="w-12 h-12 rounded-full flex items-center justify-center text-white font-bold text-lg flex-shrink-0"
            style={{ backgroundColor: member.staff_departments ? member.staff_departments.color : "#6b7280" }}
          >
            {member.first_name.charAt(0)}{member.last_name.charAt(0)}
          </div>
          <div>
            <h1 className="text-2xl font-bold text-gray-900">
              {member.first_name} {member.last_name}
            </h1>
            <div className="flex items-center gap-2 flex-wrap">
              {member.job_title_value && <span className="text-sm text-gray-500">{member.job_title_value}</span>}
              {member.staff_departments && (
                <span
                  className="text-xs px-2 py-0.5 rounded-full text-white"
                  style={{ backgroundColor: member.staff_departments.color }}
                >
                  {member.staff_departments.name}
                </span>
              )}
              {superAdmin && riservati && (
                <span className="text-xs bg-purple-100 text-purple-700 px-2 py-0.5 rounded-full">
                  Alias
                </span>
              )}
              {member.is_extra && (
                <span className="text-xs bg-amber-100 text-amber-700 px-2 py-0.5 rounded-full flex items-center gap-1">
                  <UserCheck size={11} />
                  Extra
                </span>
              )}
              {!member.is_active && (
                <span className="text-xs bg-gray-100 text-gray-500 px-2 py-0.5 rounded-full">
                  {statoArchivio(member) === "archiviato" ? "Archiviato" : "Non attivo"}
                </span>
              )}
            </div>
          </div>
        </div>
        {canManage && (
          <button
            onClick={function() { navigate("/staff/" + params.id + "/modifica"); }}
            className="flex items-center gap-2 bg-wine-700 text-white px-4 py-2 rounded-lg hover:bg-wine-800 transition-colors text-sm"
          >
            <Edit size={15} />
            Modifica
          </button>
        )}
      </div>

      {/* Alert contratto */}
      {contractExpiring && (
        <div className="mb-4 flex items-center gap-3 bg-amber-50 border border-amber-200 text-amber-800 px-4 py-3 rounded-lg">
          <AlertTriangle size={18} className="flex-shrink-0" />
          <span className="text-sm font-medium">Contratto in scadenza il {formatDateShort(member.contract_end_date)} ({days} giorni)</span>
        </div>
      )}
      {contractExpired && (
        <div className="mb-4 flex items-center gap-3 bg-red-50 border border-red-200 text-red-800 px-4 py-3 rounded-lg">
          <AlertTriangle size={18} className="flex-shrink-0" />
          <span className="text-sm font-medium">Contratto scaduto il {formatDateShort(member.contract_end_date)}</span>
        </div>
      )}

      <div className="grid grid-cols-1 md:grid-cols-2 gap-4">

        {/* Dati anagrafici */}
        <div className="bg-white rounded-xl border border-gray-200 p-5">
          <div className="flex items-center gap-2 mb-4">
            <User size={16} className="text-wine-600" />
            <h2 className="font-semibold text-gray-800">Dati anagrafici</h2>
          </div>
          <dl className="space-y-2 text-sm">
            {member.fiscal_code && (
              <div className="flex justify-between">
                <dt className="text-gray-500">Codice Fiscale</dt>
                <dd className="font-mono font-medium text-gray-800">{member.fiscal_code}</dd>
              </div>
            )}
            {member.birth_date && (
              <div className="flex justify-between">
                <dt className="text-gray-500">Data nascita</dt>
                <dd className="text-gray-800">{formatDate(member.birth_date)}</dd>
              </div>
            )}
            {member.birth_place && (
              <div className="flex justify-between">
                <dt className="text-gray-500">Luogo nascita</dt>
                <dd className="text-gray-800">{member.birth_place}</dd>
              </div>
            )}
            {member.phone && (
              <div className="flex justify-between">
                <dt className="text-gray-500 flex items-center gap-1"><Phone size={12} /> Telefono</dt>
                <dd className="text-gray-800">{member.phone}</dd>
              </div>
            )}
            {member.email && (
              <div className="flex justify-between gap-4">
                <dt className="text-gray-500 flex items-center gap-1"><Mail size={12} /> Email</dt>
                <dd className="text-gray-800 truncate">{member.email}</dd>
              </div>
            )}
            {(member.address || member.city) && (
              <div className="flex justify-between">
                <dt className="text-gray-500 flex items-center gap-1"><MapPin size={12} /> Indirizzo</dt>
                <dd className="text-gray-800 text-right">{[member.address, member.city].filter(Boolean).join(", ")}</dd>
              </div>
            )}
          </dl>
        </div>

        {/* Contratto */}
        <div className="bg-white rounded-xl border border-gray-200 p-5">
          <div className="flex items-center gap-2 mb-4">
            <Briefcase size={16} className="text-wine-600" />
            <h2 className="font-semibold text-gray-800">Contratto</h2>
          </div>
          <dl className="space-y-2 text-sm">
            <div className="flex justify-between">
              <dt className="text-gray-500">Tipo personale</dt>
              <dd className="font-medium text-gray-800">
                {member.is_extra ? (
                  <span className="inline-flex items-center gap-1 text-amber-700">
                    <UserCheck size={13} /> Extra / avventizio
                  </span>
                ) : "Strutturato"}
              </dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-gray-500">Tipo contratto</dt>
              <dd className="font-medium text-gray-800">{CONTRACT_LABELS[member.contract_type] || member.contract_type || "—"}</dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-gray-500">Ore settimanali</dt>
              <dd className="text-gray-800">{member.weekly_hours || "—"}</dd>
            </div>
            {member.hire_date && (
              <div className="flex justify-between">
                <dt className="text-gray-500">Data assunzione</dt>
                <dd className="text-gray-800">{formatDate(member.hire_date)}</dd>
              </div>
            )}
            {member.contract_end_date && (
              <div className="flex justify-between">
                <dt className="text-gray-500">
                  {cessazioneInVigore(member) ? "Fine rapporto" : "Scadenza"}
                </dt>
                <dd className={"font-medium " + (contractExpired ? "text-red-600" : contractExpiring ? "text-amber-600" : "text-gray-800")}>
                  {formatDate(member.contract_end_date)}
                </dd>
              </div>
            )}
            {/* Il campo MEMORIA (migrazione 47): cosa il contratto prevedeva
                prima che la cessazione lo accorciasse. Nessun calcolo lo legge,
                serve solo a non perdere il fatto. */}
            {member.contract_end_date_prevista && (
              <div className="flex justify-between">
                <dt className="text-gray-500">Scadenza prevista</dt>
                <dd className="text-gray-400 line-through">
                  {formatDate(member.contract_end_date_prevista)}
                </dd>
              </div>
            )}
          </dl>
        </div>

        {/* Dati veri e Alias (migrazione 78): solo super admin */}
        {superAdmin && (
          <div className="bg-white rounded-xl border border-purple-200 p-5 md:col-span-2">
            <div className="flex items-center gap-2 mb-3 flex-wrap">
              <User size={16} className="text-purple-600" />
              <h2 className="font-semibold text-gray-800 flex-1">{riservati ? "Dati veri (li vedi solo tu)" : "Alias"}</h2>
              {!formAlias && (
                <button
                  onClick={function() { setFormAlias({ nome: riservati ? member.first_name : "", cognome: riservati ? member.last_name : "" }); }}
                  className="border border-purple-300 text-purple-700 px-3 py-1.5 rounded-lg text-sm hover:bg-purple-50">
                  {riservati ? "Cambia Alias" : "Metti Alias"}
                </button>
              )}
            </div>
            {riservati ? (
              <dl className="grid grid-cols-1 sm:grid-cols-2 gap-x-6 gap-y-2 text-sm">
                <div className="flex justify-between"><dt className="text-gray-500">Nome vero</dt><dd className="font-medium text-gray-800">{[riservati.first_name, riservati.last_name].filter(Boolean).join(" ") || "manca"}</dd></div>
                <div className="flex justify-between"><dt className="text-gray-500">Codice Fiscale</dt><dd className="font-mono text-gray-800">{riservati.fiscal_code || "manca"}</dd></div>
                <div className="flex justify-between"><dt className="text-gray-500">Data nascita</dt><dd className="text-gray-800">{riservati.birth_date ? formatDate(riservati.birth_date) : "manca"}</dd></div>
                <div className="flex justify-between"><dt className="text-gray-500">Luogo nascita</dt><dd className="text-gray-800">{riservati.birth_place || "manca"}</dd></div>
                <div className="flex justify-between"><dt className="text-gray-500">Indirizzo</dt><dd className="text-gray-800 text-right">{[riservati.address, riservati.city].filter(Boolean).join(", ") || "manca"}</dd></div>
                <div className="flex justify-between gap-4"><dt className="text-gray-500">Email</dt><dd className="text-gray-800 truncate">{riservati.email || "manca"}</dd></div>
              </dl>
            ) : (
              <p className="text-sm text-gray-500">Questa scheda mostra il nome vero. Con l'Alias tutti vedranno un altro nome; i dati veri li vedrai solo tu.</p>
            )}
            {formAlias && (
              <div className="mt-3 border-t border-purple-100 pt-3 flex flex-wrap gap-2 items-end">
                <label className="text-sm">
                  <span className="block text-gray-500 mb-1">Nome dell'Alias</span>
                  <input type="text" value={formAlias.nome}
                    onChange={function(e) { setFormAlias({ nome: e.target.value, cognome: formAlias.cognome }); }}
                    className="px-3 py-2 border border-gray-300 rounded-lg" />
                </label>
                <label className="text-sm">
                  <span className="block text-gray-500 mb-1">Cognome dell'Alias</span>
                  <input type="text" value={formAlias.cognome}
                    onChange={function(e) { setFormAlias({ nome: formAlias.nome, cognome: e.target.value }); }}
                    className="px-3 py-2 border border-gray-300 rounded-lg" />
                </label>
                <button disabled={salvandoExtra} onClick={salvaAlias}
                  className="bg-purple-700 text-white px-4 py-2 rounded-lg text-sm hover:bg-purple-800 disabled:opacity-50">
                  Salva Alias
                </button>
                <button onClick={function() { setFormAlias(null); }}
                  className="border border-gray-300 text-gray-600 px-4 py-2 rounded-lg text-sm hover:bg-gray-50">
                  Annulla
                </button>
              </div>
            )}
          </div>
        )}

        {/* Storico dei contratti (migrazione 79): solo super admin */}
        {superAdmin && (
          <div className="bg-white rounded-xl border border-purple-200 p-5 md:col-span-2">
            <div className="flex items-center gap-2 mb-1 flex-wrap">
              <Briefcase size={16} className="text-purple-600" />
              <h2 className="font-semibold text-gray-800 flex-1">Contratti (li vedi solo tu)</h2>
              {!formContratto && (
                <button onClick={nuovoContratto}
                  className="flex items-center gap-1 border border-purple-300 text-purple-700 px-3 py-1.5 rounded-lg text-sm hover:bg-purple-50">
                  <Plus size={14} /> Aggiungi contratto
                </button>
              )}
            </div>
            {contratti.length > 0 && (
              <p className="text-xs text-gray-500 mb-3">
                Primo contratto registrato nel programma: {contratti[contratti.length - 1].inizio ? "dal " + formatDateShort(contratti[contratti.length - 1].inizio) : "inizio mancante"}.
                Stipendi, Giornate e Turni contano questi periodi.
              </p>
            )}
            {contratti.length === 0 && !formContratto && (
              <p className="text-sm text-gray-500">Nessun contratto registrato: Stipendi, Giornate e Turni usano le date della scheda.</p>
            )}
            {contratti.length > 0 && (
              <div className="overflow-x-auto">
                <table className="w-full text-sm">
                  <thead>
                    <tr className="text-left text-xs text-gray-500 border-b">
                      <th className="py-1 pr-2">Dal</th>
                      <th className="py-1 pr-2">Al</th>
                      <th className="py-1 pr-2">Tipo</th>
                      <th className="py-1 pr-2">Qualifica</th>
                      <th className="py-1 pr-2">Ore</th>
                      <th className="py-1 pr-2">Protocollo</th>
                      <th className="py-1 pr-2">Ferie riportate</th>
                      <th className="py-1 pr-2">Da</th>
                      <th className="py-1"></th>
                    </tr>
                  </thead>
                  <tbody>
                    {contratti.map(function(c) {
                      return (
                        <tr key={c.id} className="border-b border-gray-100">
                          <td className="py-1.5 pr-2">{c.inizio ? formatDateShort(c.inizio) : <span className="text-red-600">manca</span>}</td>
                          <td className="py-1.5 pr-2">{c.fine ? formatDateShort(c.fine) : "senza fine"}</td>
                          <td className="py-1.5 pr-2">{CONTRACT_LABELS[c.tipo] || c.tipo || "—"}</td>
                          <td className="py-1.5 pr-2">{c.qualifica || "—"}</td>
                          <td className="py-1.5 pr-2">{c.ore === null || c.ore === undefined ? "—" : c.ore}</td>
                          <td className="py-1.5 pr-2 font-mono text-xs">{c.protocollo || "—"}</td>
                          <td className="py-1.5 pr-2">{c.ferie_riportate || 0}</td>
                          <td className="py-1.5 pr-2 text-xs text-gray-500">{c.origine === "unilav" ? "UniLav" : c.origine === "scheda" ? "scheda" : "a mano"}</td>
                          <td className="py-1.5 whitespace-nowrap text-right">
                            <button onClick={function() { correggiContratto(c); }}
                              className="text-xs text-purple-700 hover:underline mr-3">Correggi</button>
                            <button onClick={function() { eliminaContratto(c); }}
                              className="text-xs text-red-600 hover:underline">Elimina</button>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
            {formContratto && (
              <div className="mt-3 border-t border-purple-100 pt-3 space-y-3">
                <div className="text-sm font-medium text-gray-800">{formContratto.id ? "Correggi il contratto" : "Nuovo contratto"}</div>
                <div className="grid grid-cols-2 sm:grid-cols-4 gap-2">
                  <label className="text-sm"><span className="block text-gray-500 mb-1">Dal</span>
                    <input type="date" value={formContratto.inizio} onChange={function(e) { cambiaContratto("inizio", e.target.value); }}
                      className="w-full px-2 py-2 border border-gray-300 rounded-lg" /></label>
                  <label className="text-sm"><span className="block text-gray-500 mb-1">Al (vuoto = senza fine)</span>
                    <input type="date" value={formContratto.fine} onChange={function(e) { cambiaContratto("fine", e.target.value); }}
                      className="w-full px-2 py-2 border border-gray-300 rounded-lg" /></label>
                  <label className="text-sm"><span className="block text-gray-500 mb-1">Ore settimanali</span>
                    <input type="number" value={formContratto.ore} onChange={function(e) { cambiaContratto("ore", e.target.value); }}
                      className="w-full px-2 py-2 border border-gray-300 rounded-lg" /></label>
                  <label className="text-sm"><span className="block text-gray-500 mb-1">Ferie riportate (giorni)</span>
                    <input type="text" inputMode="decimal" value={formContratto.ferie_riportate} onChange={function(e) { cambiaContratto("ferie_riportate", e.target.value); }}
                      className="w-full px-2 py-2 border border-gray-300 rounded-lg" /></label>
                </div>
                <div>
                  <span className="block text-sm text-gray-500 mb-1">Tipo</span>
                  <div className="flex flex-wrap gap-2">
                    {Object.keys(CONTRACT_LABELS).map(function(k) {
                      return (
                        <button key={k} type="button" onClick={function() { cambiaContratto("tipo", formContratto.tipo === k ? "" : k); }}
                          className={formContratto.tipo === k ? "px-3 py-1.5 rounded-lg text-sm bg-purple-700 text-white" : "px-3 py-1.5 rounded-lg text-sm border border-gray-300 text-gray-700"}>
                          {CONTRACT_LABELS[k]}
                        </button>
                      );
                    })}
                  </div>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
                  <label className="text-sm"><span className="block text-gray-500 mb-1">Qualifica</span>
                    <input type="text" value={formContratto.qualifica} onChange={function(e) { cambiaContratto("qualifica", e.target.value); }}
                      className="w-full px-2 py-2 border border-gray-300 rounded-lg" /></label>
                  <label className="text-sm"><span className="block text-gray-500 mb-1">Protocollo UniLav</span>
                    <input type="text" value={formContratto.protocollo} onChange={function(e) { cambiaContratto("protocollo", e.target.value); }}
                      className="w-full px-2 py-2 border border-gray-300 rounded-lg" /></label>
                  <label className="text-sm"><span className="block text-gray-500 mb-1">Note</span>
                    <input type="text" value={formContratto.note} onChange={function(e) { cambiaContratto("note", e.target.value); }}
                      className="w-full px-2 py-2 border border-gray-300 rounded-lg" /></label>
                </div>
                <p className="text-xs text-gray-500">Qui cambia solo lo storico dei contratti: le date della scheda restano come sono.</p>
                <div className="flex gap-2">
                  <button disabled={salvandoExtra} onClick={salvaContratto}
                    className="bg-purple-700 text-white px-4 py-2 rounded-lg text-sm hover:bg-purple-800 disabled:opacity-50">
                    Salva contratto
                  </button>
                  <button onClick={function() { setFormContratto(null); }}
                    className="border border-gray-300 text-gray-600 px-4 py-2 rounded-lg text-sm hover:bg-gray-50">
                    Annulla
                  </button>
                </div>
              </div>
            )}
          </div>
        )}

        {/* Disponibilità settimanale */}
        <div className="bg-white rounded-xl border border-gray-200 p-5">
          <div className="flex items-center gap-2 mb-4">
            <Clock size={16} className="text-wine-600" />
            <h2 className="font-semibold text-gray-800">Disponibilità settimanale</h2>
          </div>
          {availability.length === 0 ? (
            <p className="text-sm text-gray-400">Nessuna disponibilità impostata</p>
          ) : (
            <div className="grid grid-cols-7 gap-1">
              {DAY_NAMES.map(function(dayShort, idx) {
                var slots = availability.filter(function(a) { return a.day_of_week === idx; });
                var hasSlot = slots.length > 0;
                return (
                  <div key={idx} className="text-center">
                    <div className={"text-xs font-medium mb-1 " + (hasSlot ? "text-wine-700" : "text-gray-300")}>
                      {dayShort}
                    </div>
                    {slots.map(function(s) {
                      return (
                        <div
                          key={s.id}
                          className="text-xs bg-wine-100 text-wine-700 rounded px-1 py-0.5 mb-1"
                          title={MEAL_LABELS[s.meal_type]}
                        >
                          {s.meal_type === "both" ? "P+C" : s.meal_type === "lunch" ? "P" : "C"}
                        </div>
                      );
                    })}
                    {!hasSlot && <div className="text-gray-200 text-xs">—</div>}
                  </div>
                );
              })}
            </div>
          )}
          {canManage && (
            <button
              onClick={function() { navigate("/staff/" + params.id + "/modifica"); }}
              className="mt-3 text-xs text-wine-600 hover:text-wine-800 underline"
            >
              Modifica disponibilità
            </button>
          )}
        </div>

        {/* ─────────────────────────────────────────────────────────────
            CESSAZIONE (migrazione 47)
            Compare solo se una cessazione e' registrata. I dati sono campi,
            non una frase nelle note: si possono leggere, filtrare e correggere.
        ───────────────────────────────────────────────────────────────── */}
        {member.data_cessazione && (
          <div className="bg-white rounded-xl border border-gray-300 p-5">
            <div className="flex items-center gap-2 mb-4">
              <UserX size={16} className="text-gray-600" />
              <h2 className="font-semibold text-gray-800">{cessazioneInVigore(member) ? "Cessazione" : "Cessazione precedente"}</h2>
              <span className="text-xs bg-gray-100 text-gray-600 px-2 py-0.5 rounded-full">
                {member.cessazione_origine === "unilav" ? "da UniLav" : (member.cessazione_origine === "manuale" ? "registrata a mano" : "origine non nota")}
              </span>
            </div>
            <dl className="space-y-2 text-sm">
              <div className="flex justify-between">
                <dt className="text-gray-500">Data di cessazione</dt>
                <dd className="font-semibold text-gray-900">{formatDate(member.data_cessazione)}</dd>
              </div>
              {member.cessazione_motivo && (
                <div className="flex justify-between gap-4">
                  <dt className="text-gray-500 flex-shrink-0">Motivo</dt>
                  <dd className="text-gray-800 text-right">
                    {member.cessazione_codice && (
                      <span className="font-mono text-xs bg-gray-100 px-1.5 py-0.5 rounded mr-1.5">
                        {member.cessazione_codice}
                      </span>
                    )}
                    {member.cessazione_motivo}
                  </dd>
                </div>
              )}
              {member.cessazione_protocollo && (
                <div className="flex justify-between">
                  <dt className="text-gray-500">Protocollo</dt>
                  <dd className="text-gray-800 font-mono text-xs">{member.cessazione_protocollo}</dd>
                </div>
              )}
              {(member.cessazione_registrata_da || member.cessazione_registrata_il) && (
                <div className="flex justify-between gap-4">
                  <dt className="text-gray-500 flex-shrink-0">Registrata</dt>
                  <dd className="text-gray-400 text-xs text-right">
                    {member.cessazione_registrata_da}
                    {member.cessazione_registrata_da && member.cessazione_registrata_il && " — "}
                    {member.cessazione_registrata_il ? formatDateTime(member.cessazione_registrata_il) : ""}
                  </dd>
                </div>
              )}
            </dl>
            <div className="mt-4 pt-4 border-t border-gray-100 text-sm text-gray-500">
              {cessazioneInVigore(member) ? "L’ultima busta paga è quella di " : "Ha un contratto nuovo dal " + formatDate(member.hire_date) + ". L’ultima busta di quel rapporto è quella di "}
              <strong>{meseAnnoDi(member.data_cessazione)}</strong>.
            </div>
            {/* Non per un riassunto: correggerla chiuderebbe il contratto nuovo. */}
            {canManage && cessazioneInVigore(member) && (
              <button
                onClick={function() { navigate("/staff/cessazione"); }}
                className="mt-3 text-sm text-wine-600 hover:text-wine-800 underline">
                Correggi la cessazione
              </button>
            )}
          </div>
        )}

        {/* Note */}
        {member.notes && (
          <div className="bg-white rounded-xl border border-gray-200 p-5">
            <div className="flex items-center gap-2 mb-4">
              <MapPin size={16} className="text-wine-600" />
              <h2 className="font-semibold text-gray-800">Note interne</h2>
            </div>
            <p className="text-sm text-gray-700 whitespace-pre-wrap">{member.notes}</p>
          </div>
        )}

      </div>

      {/* Sezione Ferie e Assenze */}
      <div className="mt-4 bg-white rounded-xl border border-gray-200 p-5">
        <div className="flex items-center justify-between mb-4">
          <div className="flex items-center gap-2">
            <Calendar size={16} className="text-wine-600" />
            <h2 className="font-semibold text-gray-800">Ferie e Assenze</h2>
          </div>
          {canManage && (
            <button
              onClick={function() { setShowLeaveForm(!showLeaveForm); }}
              className="flex items-center gap-1 bg-wine-100 text-wine-700 px-3 py-1.5 rounded-lg text-sm hover:bg-wine-200 transition-colors"
            >
              <Plus size={14} />
              Nuova richiesta
            </button>
          )}
        </div>

        {/* Form nuova assenza */}
        {showLeaveForm && (
          <div className="mb-4 bg-wine-50 border border-wine-200 rounded-xl p-4">
            <h3 className="font-medium text-wine-800 mb-3 text-sm">Nuova richiesta assenza</h3>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className="block text-xs font-medium text-gray-700 mb-1">Tipo</label>
                <select
                  value={leaveType}
                  onChange={function(e) { setLeaveType(e.target.value); }}
                  className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                >
                  <option value="ferie">Ferie</option>
                  <option value="permesso">Permesso</option>
                  <option value="malattia">Malattia</option>
                  <option value="altro">Altro</option>
                </select>
              </div>
              <div>
                <label className="block text-xs font-medium text-gray-700 mb-1">Note</label>
                <input
                  type="text"
                  value={leaveNotes}
                  onChange={function(e) { setLeaveNotes(e.target.value); }}
                  className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                  placeholder="Opzionale"
                />
              </div>
              <div>
                <label className="block text-xs font-medium text-gray-700 mb-1">Data inizio</label>
                <input
                  type="date"
                  value={leaveStart}
                  onChange={function(e) { setLeaveStart(e.target.value); }}
                  className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                />
              </div>
              <div>
                <label className="block text-xs font-medium text-gray-700 mb-1">Data fine</label>
                <input
                  type="date"
                  value={leaveEnd}
                  onChange={function(e) { setLeaveEnd(e.target.value); }}
                  className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                />
              </div>
            </div>
            <div className="flex gap-2 mt-3">
              <button
                onClick={function() { setShowLeaveForm(false); }}
                className="flex-1 border border-gray-200 text-gray-600 py-2 rounded-lg text-sm hover:bg-gray-50 transition-colors"
              >
                Annulla
              </button>
              <button
                onClick={submitLeave}
                disabled={savingLeave}
                className="flex-1 bg-wine-700 text-white py-2 rounded-lg text-sm hover:bg-wine-800 transition-colors disabled:opacity-50"
              >
                {savingLeave ? "Salvataggio..." : "Salva richiesta"}
              </button>
            </div>
          </div>
        )}

        {/* Assenze correnti e future */}
        {upcomingLeaves.length === 0 && !showLeaveForm ? (
          <p className="text-sm text-gray-400">Nessuna assenza registrata</p>
        ) : (
          <div className="space-y-2">
            {upcomingLeaves.map(function(leave) {
              return (
                <div key={leave.id} className="flex items-center gap-3 p-3 rounded-lg border border-gray-100 bg-gray-50">
                  <div className="flex-1">
                    <div className="flex items-center gap-2 flex-wrap">
                      <span className="text-sm font-medium text-gray-800">
                        {LEAVE_TYPE_LABELS[leave.leave_type] || leave.leave_type}
                      </span>
                      <span className={"text-xs px-2 py-0.5 rounded-full font-medium " + (LEAVE_STATUS_COLORS[leave.status] || "bg-gray-100 text-gray-600")}>
                        {leave.status}
                      </span>
                    </div>
                    <div className="text-xs text-gray-500 mt-0.5">
                      {formatDateShort(leave.start_date)} → {formatDateShort(leave.end_date)}
                      <span className="ml-2 text-gray-400">({leaveDays(leave.start_date, leave.end_date)} giorni)</span>
                    </div>
                    {leave.notes && <div className="text-xs text-gray-400 mt-0.5">{leave.notes}</div>}
                  </div>
                  {canApprove && leave.status === "richiesta" && (
                    <div className="flex gap-1">
                      <button
                        onClick={function() { approveLeave(leave.id); }}
                        className="p-1.5 hover:bg-green-100 rounded text-gray-400 hover:text-green-600 transition-colors"
                        title="Approva"
                      >
                        <CheckCircle size={16} />
                      </button>
                      <button
                        onClick={function() { rejectLeave(leave.id); }}
                        className="p-1.5 hover:bg-red-100 rounded text-gray-400 hover:text-red-600 transition-colors"
                        title="Rifiuta"
                      >
                        <XCircle size={16} />
                      </button>
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        )}

        {/* Storico assenze passate */}
        {pastLeaves.length > 0 && (
          <div className="mt-4">
            <button
              onClick={function() { setShowPastLeaves(!showPastLeaves); }}
              className="flex items-center gap-2 text-sm text-gray-500 hover:text-gray-700 transition-colors"
            >
              {showPastLeaves ? <ChevronUp size={16} /> : <ChevronDown size={16} />}
              Storico ({pastLeaves.length} assenze passate)
            </button>
            {showPastLeaves && (
              <div className="mt-2 space-y-2">
                {pastLeaves.map(function(leave) {
                  return (
                    <div key={leave.id} className="flex items-center gap-3 p-3 rounded-lg border border-gray-100 opacity-60">
                      <div className="flex-1">
                        <div className="flex items-center gap-2">
                          <span className="text-sm text-gray-700">
                            {LEAVE_TYPE_LABELS[leave.leave_type] || leave.leave_type}
                          </span>
                          <span className={"text-xs px-2 py-0.5 rounded-full " + (LEAVE_STATUS_COLORS[leave.status] || "bg-gray-100 text-gray-600")}>
                            {leave.status}
                          </span>
                        </div>
                        <div className="text-xs text-gray-400 mt-0.5">
                          {formatDateShort(leave.start_date)} → {formatDateShort(leave.end_date)}
                          <span className="ml-2">({leaveDays(leave.start_date, leave.end_date)} giorni)</span>
                        </div>
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </div>
        )}
      </div>

      {/* Archivio: archivia / riattiva / elimina (30/10/2026) */}
      {canArchive && (
        <div className="bg-white rounded-xl border border-gray-200 p-6 mt-6 mb-8">
          <div className="flex items-center gap-2 mb-2">
            <Archive size={18} className="text-gray-500" />
            <h2 className="font-semibold text-gray-800">Archivio</h2>
          </div>
          <p className="text-sm text-gray-500 mb-4">
            {statoArchivio(member) === "attivo" && "Archivia chi non viene piu' (per esempio un extra venuto una volta): sparisce dai turni senza cancellare niente. Elimina solo una scheda inserita per errore."}
            {statoArchivio(member) === "archiviato" && "Questa scheda e' archiviata: non compare nei turni. Riattivala se la persona torna a lavorare."}
            {statoArchivio(member) === "cessato" && "Questa persona e' cessata: per lei vale la Cessazione. Eliminare serve solo se la scheda e' stata inserita per errore."}
          </p>
          <div className="flex gap-2 flex-wrap">
            {statoArchivio(member) === "attivo" && (
              <button
                onClick={function() { setAzioneArchivio("archivia"); }}
                className="flex items-center gap-2 bg-gray-700 text-white px-4 py-2 rounded-lg hover:bg-gray-800 transition-colors text-sm"
              >
                <Archive size={15} />
                Archivia
              </button>
            )}
            {statoArchivio(member) === "archiviato" && (
              <button
                onClick={function() { setAzioneArchivio("riattiva"); }}
                className="flex items-center gap-2 bg-green-600 text-white px-4 py-2 rounded-lg hover:bg-green-700 transition-colors text-sm"
              >
                <ArchiveRestore size={15} />
                Riattiva
              </button>
            )}
            <button
              onClick={function() { setAzioneArchivio("elimina"); }}
              className="flex items-center gap-2 border border-red-300 text-red-700 px-4 py-2 rounded-lg hover:bg-red-50 transition-colors text-sm"
            >
              <Trash2 size={15} />
              Elimina dipendente
            </button>
          </div>
        </div>
      )}

      {azioneArchivio && (
        <ArchivioDipendente
          key={azioneArchivio}
          member={member}
          azione={azioneArchivio}
          onClose={function() { setAzioneArchivio(null); }}
          onCambiaAzione={function(a) { setAzioneArchivio(a); }}
          onDone={function(esito) {
            setAzioneArchivio(null);
            if (esito === "eliminato") { navigate("/staff"); return; }
            loadMember();
          }}
        />
      )}

    </div>
  );
}
