import { useState, useEffect } from "react";
import { useNavigate } from "react-router-dom";
import { supabase } from "../lib/supabase";
import { useAuth } from "../lib/AuthContext";
import { cessazioneInVigore } from "../lib/contratti";
import { Users, Plus, Search, ChevronRight, AlertTriangle, Phone, Mail, UserCheck, UserMinus, Archive, ArchiveRestore } from "lucide-react";
import ArchivioDipendente, { statoArchivio } from "../components/ArchivioDipendente";

var CONTRACT_LABELS = {
  indeterminato: "Indeterminato",
  determinato:   "Determinato",
  stagionale:    "Stagionale",
  collaborazione: "Collaborazione"
};

var CONTRACT_COLORS = {
  indeterminato: "bg-green-100 text-green-800",
  determinato:   "bg-blue-100 text-blue-800",
  stagionale:    "bg-yellow-100 text-yellow-800",
  collaborazione: "bg-purple-100 text-purple-800"
};

// ⚠️ Una cessazione registrata IN ANTICIPO non e' ancora avvenuta.
// is_active va a false nel momento in cui la registri, ma se la data e'
// nel futuro la persona lavora ancora: continua a comparire fra gli
// attivi, con l'avviso di quando esce. Senza questo, registrare oggi
// una cessazione del 31 agosto farebbe sparire subito qualcuno che
// deve lavorare ancora dieci giorni.
function formatDayMonth(iso) {
  if (!iso) return "";
  var p = String(iso).slice(0, 10).split("-");
  if (p.length !== 3) return String(iso);
  return p[2] + "/" + p[1] + "/" + p[0];
}

function cessazioneFutura(m) {
  if (!cessazioneInVigore(m)) return false;
  var d = new Date();
  var oggi = d.getFullYear() + "-" +
    (d.getMonth() + 1 < 10 ? "0" : "") + (d.getMonth() + 1) + "-" +
    (d.getDate() < 10 ? "0" : "") + d.getDate();
  return String(m.data_cessazione).slice(0, 10) > oggi;
}

function inForzaOggi(m) {
  if (m.is_active) return true;
  return cessazioneFutura(m);
}

function daysUntilExpiry(dateStr) {
  if (!dateStr) return null;
  var today = new Date();
  today.setHours(0, 0, 0, 0);
  var end = new Date(dateStr);
  var diff = Math.round((end - today) / (1000 * 60 * 60 * 24));
  return diff;
}

export default function StaffList() {
  var navigate = useNavigate();
  var { canEdit, isSuperAdminReale } = useAuth();
  // Alias (migrazione 78): l'etichetta e gli incroci li vede solo il super
  // admin col suo login. Serve solo a MOSTRARE: la protezione e' nel
  // database (agli altri la tabella riservata restituisce zero righe).
  var superAdmin = isSuperAdminReale();
  var [aliasIds, setAliasIds] = useState({});
  var [incroci, setIncroci] = useState([]);
  var [unendo, setUnendo] = useState(null);

  var [staff, setStaff] = useState([]);
  var [departments, setDepartments] = useState([]);
  // Reparti AGGIUNTIVI per dipendente (migrazione 45): { staff_id: [reparto, ...] }
  var [extraByStaff, setExtraByStaff] = useState({});
  var [loading, setLoading] = useState(true);
  var [search, setSearch] = useState("");
  var [filterDept, setFilterDept] = useState("all");
  var [filterActive, setFilterActive] = useState("active");
  var [filterType, setFilterType] = useState("all");

  // Permesso granulare, non ruolo rigido: cosi' vale anche per chi entra
  // con l'elevazione PIN, che hasRole ignora per progetto.
  var canManage = canEdit("staff");
  // Archiviare e riattivare (30/10/2026): anche chi gestisce i turni,
  // perche' e' dai turni che si vede chi non serve piu' in griglia.
  var canArchive = canEdit("staff") || canEdit("turni");
  var [azioneArchivio, setAzioneArchivio] = useState(null);

  useEffect(function() {
    loadDepartments();
    loadExtraDepartments();
    loadStaff();
  }, []);

  useEffect(function() {
    if (superAdmin) loadAlias();
  }, [superAdmin]);

  function loadAlias() {
    supabase
      .from("staff_dati_riservati")
      .select("staff_id")
      .then(function(result) {
        if (result.error) return;
        var mappa = {};
        (result.data || []).forEach(function(r) { mappa[r.staff_id] = true; });
        setAliasIds(mappa);
      });
    supabase
      .rpc("dipendente_incroci_alias")
      .then(function(result) {
        if (!result.error) setIncroci(result.data || []);
      });
  }

  // Unisce la scheda normale nella scheda Alias (migrazione 78/79): il
  // database rifiuta se la scheda normale ha gia' una storia.
  function unisci(inc) {
    if (!confirm("Unire la scheda «" + inc.scheda_nome + "» nella scheda Alias «" + inc.alias_nome + "»?\n\nI dati che mancano all'Alias passano a lui, i contratti si spostano, poi la scheda «" + inc.scheda_nome + "» si cancella. Dove i valori sono diversi vince la scheda Alias.")) return;
    setUnendo(inc.scheda + "-" + inc.alias);
    supabase
      .rpc("dipendente_fondi_in_alias", { p_nuova: inc.scheda, p_alias: inc.alias })
      .then(function(result) {
        setUnendo(null);
        if (result.error) {
          alert(result.error.message);
          return;
        }
        alert(result.data || "Schede unite.");
        loadStaff();
        loadAlias();
      });
  }

  function loadExtraDepartments() {
    supabase
      .from("staff_member_departments")
      .select("staff_id, staff_departments(id, name, color)")
      .then(function(result) {
        if (result.error) return;
        var mappa = {};
        (result.data || []).forEach(function(r) {
          if (!r.staff_departments) return;
          if (!mappa[r.staff_id]) mappa[r.staff_id] = [];
          mappa[r.staff_id].push(r.staff_departments);
        });
        setExtraByStaff(mappa);
      });
  }

  function loadDepartments() {
    supabase
      .from("staff_departments")
      .select("*")
      .order("sort_order")
      .then(function(result) {
        if (!result.error) setDepartments(result.data || []);
      });
  }

  function loadStaff() {
    setLoading(true);
    supabase
      .from("staff_members")
      .select("*, staff_departments(id, name, color)")
      .order("last_name")
      .then(function(result) {
        if (result.error) {
          alert("Errore nel caricamento staff: " + result.error.message);
        } else {
          setStaff(result.data || []);
        }
        setLoading(false);
      });
  }

  var filtered = staff.filter(function(s) {
    var matchSearch =
      search === "" ||
      (s.first_name + " " + s.last_name).toLowerCase().indexOf(search.toLowerCase()) !== -1 ||
      (s.job_title_value && s.job_title_value.toLowerCase().indexOf(search.toLowerCase()) !== -1);

    var matchDept =
      filterDept === "all" ||
      (s.department_id && s.department_id.toString() === filterDept);

    var matchActive =
      filterActive === "all" ||
      (filterActive === "active" && inForzaOggi(s)) ||
      (filterActive === "inactive" && !inForzaOggi(s)) ||
      (filterActive === "archived" && statoArchivio(s) === "archiviato");

    var matchType =
      filterType === "all" ||
      (filterType === "strutturati" && !s.is_extra) ||
      (filterType === "extra" && s.is_extra);

    return matchSearch && matchDept && matchActive && matchType;
  });

  var expiringCount = staff.filter(function(s) {
    var days = daysUntilExpiry(s.contract_end_date);
    return inForzaOggi(s) && !cessazioneInVigore(s) && days !== null && days >= 0 && days <= 60;
  }).length;

  if (loading) {
    return (
      <div className="flex items-center justify-center h-64">
        <div className="text-wine-600 text-lg">Caricamento staff...</div>
      </div>
    );
  }

  return (
    <div className="max-w-5xl mx-auto">

      {/* Header */}
      <div className="flex items-center justify-between mb-6">
        <div className="flex items-center gap-3">
          <div className="bg-wine-100 p-2 rounded-lg">
            <Users className="text-wine-700" size={24} />
          </div>
          <div>
            <h1 className="text-2xl font-bold text-gray-900">Staff</h1>
            <p className="text-sm text-gray-500">{staff.filter(function(s) { return inForzaOggi(s); }).length} dipendenti attivi</p>
          </div>
        </div>
        {canManage && (
          <div className="flex items-center gap-2 flex-wrap">
            <button
              onClick={function() { navigate("/staff/cessazione"); }}
              className="flex items-center gap-2 border border-gray-300 text-gray-700 px-4 py-2 rounded-lg hover:bg-gray-50 transition-colors"
              title="Registra una cessazione da UniLav o a mano"
            >
              <UserMinus size={18} />
              Cessazione
            </button>
            <button
              onClick={function() { navigate("/staff/nuovo"); }}
              className="flex items-center gap-2 bg-wine-700 text-white px-4 py-2 rounded-lg hover:bg-wine-800 transition-colors"
            >
              <Plus size={18} />
              Nuovo dipendente
            </button>
          </div>
        )}
      </div>

      {/* Incroci con le schede Alias: solo super admin */}
      {superAdmin && incroci.length > 0 && (
        <div className="mb-4 bg-purple-50 border border-purple-200 rounded-lg px-4 py-3">
          <div className="text-sm font-semibold text-purple-900 mb-1">
            Possibili doppioni di una scheda Alias ({incroci.length})
          </div>
          <p className="text-xs text-purple-700 mb-2">
            Queste schede hanno lo stesso codice fiscale o lo stesso nome vero di una scheda Alias. Le vedi solo tu.
          </p>
          {incroci.map(function(inc) {
            var chiave = inc.scheda + "-" + inc.alias;
            return (
              <div key={chiave} className="flex items-center gap-2 py-2 border-t border-purple-100 flex-wrap">
                <div className="flex-1 min-w-0 text-sm text-gray-900">
                  <span className="font-medium">{inc.scheda_nome}</span>
                  <span className="text-gray-500"> e l'Alias </span>
                  <span className="font-medium">{inc.alias_nome}</span>
                  <span className="text-xs text-gray-500"> — stesso {inc.motivo}</span>
                </div>
                <button
                  onClick={function() { navigate("/staff/" + inc.scheda); }}
                  className="border border-purple-300 text-purple-700 px-3 py-1.5 rounded-lg text-sm hover:bg-purple-100">
                  Apri la scheda
                </button>
                <button
                  onClick={function() { navigate("/staff/" + inc.alias); }}
                  className="border border-purple-300 text-purple-700 px-3 py-1.5 rounded-lg text-sm hover:bg-purple-100">
                  Apri l'Alias
                </button>
                <button
                  disabled={unendo === chiave}
                  onClick={function() { unisci(inc); }}
                  className="bg-purple-700 text-white px-3 py-1.5 rounded-lg text-sm hover:bg-purple-800 disabled:opacity-50">
                  {unendo === chiave ? "Unisco..." : "Unisci nell'Alias"}
                </button>
              </div>
            );
          })}
        </div>
      )}

      {/* Avviso contratti in scadenza */}
      {expiringCount > 0 && (
        <div className="mb-4 flex items-center gap-3 bg-amber-50 border border-amber-200 text-amber-800 px-4 py-3 rounded-lg">
          <AlertTriangle size={18} className="flex-shrink-0" />
          <span className="text-sm font-medium">
            {expiringCount} contratto{expiringCount > 1 ? "i" : ""} in scadenza nei prossimi 60 giorni
          </span>
        </div>
      )}

      {/* Filtri */}
      <div className="bg-white rounded-xl border border-gray-200 p-4 mb-4 flex flex-wrap gap-3">
        {/* Ricerca */}
        <div className="relative flex-1 min-w-48">
          <Search size={16} className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-400" />
          <input
            type="text"
            placeholder="Cerca per nome o ruolo..."
            value={search}
            onChange={function(e) { setSearch(e.target.value); }}
            className="w-full pl-9 pr-3 py-2 border border-gray-200 rounded-lg text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
          />
        </div>

        {/* Filtro reparto */}
        <select
          value={filterDept}
          onChange={function(e) { setFilterDept(e.target.value); }}
          className="px-3 py-2 border border-gray-200 rounded-lg text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
        >
          <option value="all">Tutti i reparti</option>
          {departments.map(function(d) {
            return <option key={d.id} value={d.id.toString()}>{d.name}</option>;
          })}
        </select>

        {/* Filtro tipo (strutturati / extra) */}
        <select
          value={filterType}
          onChange={function(e) { setFilterType(e.target.value); }}
          className="px-3 py-2 border border-gray-200 rounded-lg text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
        >
          <option value="all">Tutti i tipi</option>
          <option value="strutturati">Solo strutturati</option>
          <option value="extra">Solo extra</option>
        </select>

        {/* Filtro stato */}
        <select
          value={filterActive}
          onChange={function(e) { setFilterActive(e.target.value); }}
          className="px-3 py-2 border border-gray-200 rounded-lg text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
        >
          <option value="active">Attivi</option>
          <option value="inactive">Non attivi</option>
          <option value="archived">Solo archiviati</option>
          <option value="all">Tutti</option>
        </select>
      </div>

      {/* Lista */}
      {filtered.length === 0 ? (
        <div className="text-center py-16 text-gray-400">
          <Users size={48} className="mx-auto mb-3 opacity-30" />
          <p className="text-lg">Nessun dipendente trovato</p>
          {canManage && (
            <button
              onClick={function() { navigate("/staff/nuovo"); }}
              className="mt-4 text-wine-600 hover:text-wine-800 text-sm underline"
            >
              Aggiungi il primo dipendente
            </button>
          )}
        </div>
      ) : (
        <div className="space-y-2">
          {filtered.map(function(member) {
            var days = daysUntilExpiry(member.contract_end_date);
            var haCessazione = cessazioneInVigore(member);
            var expiring = !haCessazione && days !== null && days >= 0 && days <= 60;
            var expired = !haCessazione && days !== null && days < 0;

            return (
              <div
                key={member.id}
                onClick={function() { navigate("/staff/" + member.id); }}
                className={"bg-white rounded-xl border cursor-pointer hover:shadow-md transition-all " + (inForzaOggi(member) ? "border-gray-200" : "border-gray-100 opacity-60")}
              >
                <div className="flex items-center gap-4 p-4">

                  {/* Avatar */}
                  <div
                    className="w-10 h-10 rounded-full flex items-center justify-center text-white font-bold text-sm flex-shrink-0"
                    style={{ backgroundColor: member.staff_departments ? member.staff_departments.color : "#6b7280" }}
                  >
                    {member.first_name.charAt(0)}{member.last_name.charAt(0)}
                  </div>

                  {/* Info principale */}
                  <div className="flex-1 min-w-0">
                    <div className="flex items-center gap-2 flex-wrap">
                      <span className="font-semibold text-gray-900">
                        {member.last_name} {member.first_name}
                      </span>
                      {superAdmin && aliasIds[member.id] && (
                        <span className="text-xs bg-purple-100 text-purple-700 px-2 py-0.5 rounded-full">
                          Alias
                        </span>
                      )}
                      {member.is_extra && (
                        <span className="text-xs bg-amber-100 text-amber-700 px-2 py-0.5 rounded-full flex items-center gap-1">
                          <UserCheck size={10} />
                          Extra
                        </span>
                      )}
                      {cessazioneFutura(member) && (
                        <span className="text-xs bg-amber-100 text-amber-800 px-2 py-0.5 rounded-full">
                          Cessa il {formatDayMonth(member.data_cessazione)}
                        </span>
                      )}
                      {!member.is_active && !cessazioneFutura(member) && (
                        <span className="text-xs bg-gray-100 text-gray-500 px-2 py-0.5 rounded-full">
                          {member.data_cessazione ? "Cessato il " + formatDayMonth(member.data_cessazione) : "Archiviato"}
                        </span>
                      )}
                      {expiring && (
                        <span className="text-xs bg-amber-100 text-amber-700 px-2 py-0.5 rounded-full flex items-center gap-1">
                          <AlertTriangle size={10} />
                          Scade in {days} giorni
                        </span>
                      )}
                      {expired && (
                        <span className="text-xs bg-red-100 text-red-700 px-2 py-0.5 rounded-full">
                          Contratto scaduto
                        </span>
                      )}
                    </div>
                    <div className="flex items-center gap-3 mt-0.5 flex-wrap">
                      {member.job_title_value && (
                        <span className="text-sm text-gray-500">{member.job_title_value}</span>
                      )}
                      {member.staff_departments && (
                        <span
                          className="text-xs px-2 py-0.5 rounded-full text-white"
                          style={{ backgroundColor: member.staff_departments.color }}
                        >
                          {member.staff_departments.name}
                        </span>
                      )}
                      {(extraByStaff[member.id] || []).map(function(d) {
                        return (
                          <span
                            key={d.id}
                            className="text-xs px-2 py-0.5 rounded-full border bg-white"
                            style={{ color: d.color, borderColor: d.color }}
                            title="Reparto aggiuntivo: compare anche nei turni di questo reparto"
                          >
                            + {d.name}
                          </span>
                        );
                      })}
                    </div>
                  </div>

                  {/* Contatti */}
                  <div className="hidden md:flex flex-col gap-1 text-xs text-gray-400 min-w-32">
                    {member.phone && (
                      <span className="flex items-center gap-1">
                        <Phone size={11} /> {member.phone}
                      </span>
                    )}
                    {member.email && (
                      <span className="flex items-center gap-1 truncate max-w-40">
                        <Mail size={11} /> {member.email}
                      </span>
                    )}
                  </div>

                  {/* Contratto */}
                  {member.contract_type && (
                    <span className={"hidden sm:inline-block text-xs px-2 py-1 rounded-full font-medium " + (CONTRACT_COLORS[member.contract_type] || "bg-gray-100 text-gray-600")}>
                      {CONTRACT_LABELS[member.contract_type] || member.contract_type}
                    </span>
                  )}

                  {/* Archivia / Riattiva (non per i cessati: per loro c'e' la Cessazione) */}
                  {canArchive && statoArchivio(member) === "attivo" && (
                    <button
                      onClick={function(e) { e.stopPropagation(); setAzioneArchivio({ member: member, azione: "archivia" }); }}
                      className="flex items-center gap-1 text-xs border border-gray-200 text-gray-600 px-2.5 py-1.5 rounded-lg hover:bg-gray-50 flex-shrink-0"
                      title="Nascondi dai turni senza cancellare niente"
                    >
                      <Archive size={13} />
                      <span className="hidden sm:inline">Archivia</span>
                    </button>
                  )}
                  {canArchive && statoArchivio(member) === "archiviato" && (
                    <button
                      onClick={function(e) { e.stopPropagation(); setAzioneArchivio({ member: member, azione: "riattiva" }); }}
                      className="flex items-center gap-1 text-xs border border-green-300 text-green-700 px-2.5 py-1.5 rounded-lg hover:bg-green-50 flex-shrink-0"
                      title="Rimetti nei turni"
                    >
                      <ArchiveRestore size={13} />
                      <span className="hidden sm:inline">Riattiva</span>
                    </button>
                  )}

                  <ChevronRight size={18} className="text-gray-300 flex-shrink-0" />
                </div>
              </div>
            );
          })}
        </div>
      )}

      {azioneArchivio && (
        <ArchivioDipendente
          key={azioneArchivio.member.id + "-" + azioneArchivio.azione}
          member={azioneArchivio.member}
          azione={azioneArchivio.azione}
          onClose={function() { setAzioneArchivio(null); }}
          onDone={function() { setAzioneArchivio(null); loadStaff(); }}
        />
      )}
    </div>
  );
}
