import { useState, useEffect } from "react";
import { useNavigate, useParams, useLocation } from "react-router-dom";
import { supabase } from "../lib/supabase";
import { useAuth } from "../lib/AuthContext";
import { ArrowLeft, Save, UserPlus, Calendar, Briefcase, Phone, MapPin, Plus, Trash2, UserCheck, FileText, AlertTriangle, CheckCircle, UserX } from "lucide-react";
import { cercaSimili, haLettereSufficienti } from "../lib/nomiSimili";
import { statoArchivio } from "../components/ArchivioDipendente";
import * as pdfjsLib from "pdfjs-dist";
import pdfWorkerUrl from "pdfjs-dist/build/pdf.worker.min.mjs?url";

pdfjsLib.GlobalWorkerOptions.workerSrc = pdfWorkerUrl;

var DAY_NAMES = ["Domenica", "Lunedi", "Martedi", "Mercoledi", "Giovedi", "Venerdi", "Sabato"];

var EMPTY_FORM = {
  first_name:        "",
  last_name:         "",
  fiscal_code:       "",
  phone:             "",
  email:             "",
  address:           "",
  city:              "",
  birth_date:        "",
  birth_place:       "",
  department_id:     "",
  job_title_value:   "",
  contract_type:     "",
  hire_date:         "",
  contract_end_date: "",
  weekly_hours:      40,
  notes:             "",
  is_active:         true,
  is_extra:          false
};

// ============================================================
// FUNZIONI DI SUPPORTO PER LA LETTURA DELLA UNILAV
// ============================================================

function grab(text, regex) {
  var m = text.match(regex);
  return m ? m[1].replace(/\s+/g, " ").trim() : "";
}

function toIsoDate(it) {
  var m = it.match(/(\d{2})\/(\d{2})\/(\d{4})/);
  if (!m) return "";
  return m[3] + "-" + m[2] + "-" + m[1];
}

function formatIsoToIt(iso) {
  var m = (iso || "").match(/(\d{4})-(\d{2})-(\d{2})/);
  if (!m) return iso || "";
  return m[3] + "/" + m[2] + "/" + m[1];
}

function cleanComune(raw) {
  if (!raw) return "";
  var parts = raw.split("-");
  var kept = [];
  for (var i = 0; i < parts.length; i++) {
    var p = parts[i].trim();
    if (!p) continue;
    if (/^[A-Z]\d{3}$/i.test(p)) continue;
    if (/^\d{5}$/.test(p)) continue;
    kept.push(p);
  }
  return toTitleCase(kept.join(" - "));
}

function toTitleCase(s) {
  if (!s) return "";
  var lower = s.toLowerCase();
  var out = "";
  var capitalizeNext = true;
  for (var i = 0; i < lower.length; i++) {
    var ch = lower[i];
    if (capitalizeNext && /[a-zà-ù]/.test(ch)) {
      out += ch.toUpperCase();
      capitalizeNext = false;
    } else {
      out += ch;
    }
    if (ch === " " || ch === "'" || ch === "-" || ch === ".") capitalizeNext = true;
  }
  return out;
}

// Analizza il testo della UniLav e capisce se e' un'assunzione o una cessazione.
// La cessazione e' identificata dalla presenza della "Sezione 7 - Cessazione".
function parseUnilav(fullText) {
  var text = fullText.replace(/\s+/g, " ");
  var upper = text.toUpperCase();

  var isCessazione = upper.indexOf("SEZIONE 7") !== -1 && upper.indexOf("CESSAZIONE") !== -1;

  var idx2 = upper.indexOf("SEZIONE 2");
  var workerText = idx2 !== -1 ? text.slice(idx2) : text;

  var cfMatch = workerText.match(/[A-Z]{6}\d{2}[A-Z]\d{2}[A-Z]\d{3}[A-Z]/);

  var common = {
    tipo_comunicazione: isCessazione ? "cessazione" : "assunzione",
    // Come nella pagina Cessazione; se non c'e' resta vuoto (regola 61).
    protocollo:         grab(text, /Numero Protocollo\s+(\S+)/i),
    fiscal_code:        cfMatch ? cfMatch[0] : "",
    last_name:          toTitleCase(grab(workerText, /Cognome\s+(.+?)\s+Nome\s/i)),
    first_name:         toTitleCase(grab(workerText, /\sNome\s+(.+?)\s+(?:Sesso|Cittadinanza|Data di nascita)/i)),
    birth_date:         toIsoDate(grab(workerText, /Data di nascita\s+(\d{2}\/\d{2}\/\d{4})/i)),
    birth_place:        cleanComune(grab(workerText, /Comune di nascita\s+(.+?)\s+Comune domicilio/i)),
    city:               cleanComune(grab(workerText, /Comune domicilio\s+(.+?)\s+Indirizzo domicilio/i)),
    address:            toTitleCase(grab(workerText, /Indirizzo domicilio\s+(.+?)\s+(?:Livello|Sezione)/i)),
    tipologia:          grab(text, /Tipologia contrattuale\s+(.+?)\s+(?:Socio|Lavoratore|Lavoro Stagionale)/i),
    tipo_lavorazione:   grab(text, /Tipo lavorazione\s+(.+?)\s+Giornate lavorative/i),
    giornate_previste:  grab(text, /Giornate lavorative previste\s+(\d+)/i),
    ore_settimanali:    grab(text, /Ore settimanali medie\s+([\d.,]+)/i),
    qualifica:          grab(text, /Qualifica professionale\s+(.+?)\s+(?:Retribuzione|Sezione)/i),
    retribuzione:       grab(text, /Retribuzione\s+([\d.,]+)\s+Lavoro in agricoltura/i)
  };

  // ⚠️ Qui si legge SOLO l'assunzione. La cessazione ha una pagina sua
  // (/staff/cessazione, migrazione 47), che scrive data, motivo,
  // protocollo e origine — cose che questo modulo non ha dove mettere.
  // Se arriva una cessazione ci si limita a riconoscerla e a indirizzare.
  if (!isCessazione) {
    common.hire_date = toIsoDate(grab(text, /Data inizio\s+(\d{2}\/\d{2}\/\d{4})/i));
    common.contract_end_date = toIsoDate(grab(text, /Data fine\s+(\d{2}\/\d{2}\/\d{4})/i));
  }

  return common;
}

// Il giorno prima di una data ISO (trasformazione: il contratto vecchio
// finisce il giorno prima che cominci il nuovo).
function giornoPrima(iso) {
  var d = new Date(iso + "T12:00:00");
  d.setDate(d.getDate() - 1);
  return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
}

// Da quando vale la paga nuova: dal primo del mese in cui comincia il
// contratto, perche' Stipendi -> Mese usa la paga in vigore il primo del mese.
// Se in quel mese c'e' gia' una paga registrata, vale dall'inizio del
// contratto: altrimenti la vecchia, piu' recente, tornerebbe a vincere.
function pagaValidaDal(inizio, dalInVigore) {
  var primo = String(inizio).slice(0, 8) + "01";
  return dalInVigore && String(dalInVigore).slice(0, 10) >= primo ? inizio : primo;
}

function numeroIt(v, decimali) {
  var n = Number(v);
  if (isNaN(n)) return String(v);
  return n.toLocaleString("it-IT", { minimumFractionDigits: decimali, maximumFractionDigits: decimali });
}

// I dati veri di una scheda Alias (migrazione 78), nell'ordine del modulo.
var CAMPI_VERI = [
  { k: "first_name",  label: "Nome" },
  { k: "last_name",   label: "Cognome" },
  { k: "fiscal_code", label: "Codice fiscale" },
  { k: "birth_date",  label: "Data di nascita", data: true },
  { k: "birth_place", label: "Luogo di nascita" },
  { k: "address",     label: "Indirizzo" },
  { k: "city",        label: "Città" },
  { k: "email",       label: "Email" }
];

export default function StaffForm() {
  var navigate = useNavigate();
  var params = useParams();
  var { canEdit, profile, isSuperAdminReale } = useAuth();

  // Alias (78) e contratti (79): solo il super admin col suo login. Serve
  // solo a MOSTRARE: la protezione e' nel database.
  var superAdmin = isSuperAdminReale();
  var [riservati, setRiservati] = useState(null);
  var [riservatiCaricati, setRiservatiCaricati] = useState(false);
  var [riservatiErrore, setRiservatiErrore] = useState(false);
  var [veri, setVeri] = useState(null);             // copia modificabile dei dati veri
  var [unilavVeri, setUnilavVeri] = useState(null); // dati veri letti dalla UniLav su una scheda Alias
  var [aliasNuovo, setAliasNuovo] = useState({ nome: "", cognome: "" });
  var [contratti, setContratti] = useState(null);   // super admin: le righe, la piu' recente prima
  var [haPeriodi, setHaPeriodi] = useState(false);  // per tutti: la scheda ha righe di contratto?
  var [contrattoIniziale, setContrattoIniziale] = useState(null);
  var [paga, setPaga] = useState(null);             // { tipo, valore, dal } o { tipo: null }
  var [ferieResidue, setFerieResidue] = useState(null);
  var [ferieRiporto, setFerieRiporto] = useState("");
  var [pagaScelta, setPagaScelta] = useState("replico");
  var [pagaNuova, setPagaNuova] = useState("");

  var isEdit = !!params.id;

  var [form, setForm] = useState(EMPTY_FORM);
  var [mealTypes, setMealTypes] = useState([]);
  var [contractTypes, setContractTypes] = useState([]);
  var [departments, setDepartments] = useState([]);
  var [jobTitles, setJobTitles] = useState([]);
  var [availability, setAvailability] = useState([]);
  // Reparti AGGIUNTIVI (migrazione 45). Il reparto principale resta form.department_id
  // e non va mai ripetuto qui: e' l'unica regola che tiene il dato in una copia sola.
  var [repartiExtra, setRepartiExtra] = useState([]);
  var [repartiExtraIniziali, setRepartiExtraIniziali] = useState([]);
  var [loading, setLoading] = useState(isEdit);
  var [saving, setSaving] = useState(false);

  var [newDay, setNewDay] = useState("1");
  var [newMeal, setNewMeal] = useState("");

  var [unilavLoading, setUnilavLoading] = useState(false);
  var [unilavError, setUnilavError] = useState(null);
  var [unilavInfo, setUnilavInfo] = useState(null);
  var [duplicate, setDuplicate] = useState(null);
  // La cessazione NON si registra qui: se il PDF caricato ne e' una,
  // si accende questo flag e si indirizza alla pagina dedicata.
  var [cessazioneRilevata, setCessazioneRilevata] = useState(false);

  // ── DOPPIONI (30/10/2026, caso AMHED / Ahmed Juned) ──
  // Tutto lo staff, anche archiviati e cessati: si legge una volta sola
  // e serve a riconoscere i nomi simili PRIMA che nasca una scheda nuova.
  var [tuttoStaff, setTuttoStaff] = useState(null);
  // Dopo la UniLav, se nessuno ha quel codice fiscale: nomi simili e
  // schede provvisorie (senza codice fiscale) che potrebbero essere lui.
  var [proposte, setProposte] = useState(null);
  // Al salvataggio a mano: nomi simili gia' in anagrafica.
  var [similiSalvataggio, setSimiliSalvataggio] = useState(null);
  // "E' un'altra persona": non si chiede una seconda volta.
  var [nuovaConfermata, setNuovaConfermata] = useState(false);

  // ── COMPLETARE UNA SCHEDA PROVVISORIA CON LA UNILAV ──
  // Si arriva qui in modifica con location.state.unilav: i dati letti
  // dal PDF si applicano alla scheda esistente, che diventa quella
  // ufficiale e si tiene i turni gia' assegnati. Si applicano solo
  // quando la scheda E i tipi di contratto sono arrivati davvero
  // (regola 50: si aspetta il dato, non una spia).
  var location = useLocation();
  var unilavDaApplicare = isEdit && location.state && location.state.unilav ? location.state.unilav : null;
  var [recordCaricato, setRecordCaricato] = useState(false);
  var [configCaricata, setConfigCaricata] = useState(false);
  var [unilavApplicata, setUnilavApplicata] = useState(false);
  var [eraArchiviata, setEraArchiviata] = useState(false);
  var [cfAltrui, setCfAltrui] = useState(null);

  // Permesso granulare, non ruolo rigido: cosi' vale anche per chi entra
  // con l'elevazione PIN, che hasRole ignora per progetto.
  var canManage = canEdit("staff");

  useEffect(function() {
    loadConfigOptions();
    loadDepartments();
    if (isEdit) loadStaffMember();
    if (isEdit) loadHaPeriodi();
  }, []);

  // Lo staff per i doppioni si legge quando si sa se l'utente e' il super
  // admin: lui confronta anche i nomi veri delle schede Alias.
  useEffect(function() {
    if (!isEdit) caricaTuttoStaff();
  }, [superAdmin]);

  useEffect(function() {
    if (!isEdit) { setContratti([]); return; }
    // Il profilo puo' arrivare dopo: prima non si sa se e' il super admin.
    if (!profile) return;
    if (!superAdmin) { setRiservatiCaricati(true); return; }
    loadRiservati();
    loadContratti();
    loadPaga();
  }, [superAdmin, !!profile]);

  useEffect(function() {
    if (!unilavDaApplicare || unilavApplicata) return;
    if (!recordCaricato || !configCaricata || !riservatiCaricati) return;
    applyParsedData(unilavDaApplicare);
    // Una UniLav di assunzione dice che lavora: se era archiviata torna attiva.
    handleChange("is_active", true);
    setUnilavInfo(unilavDaApplicare);
    setUnilavApplicata(true);
    controllaCfAltrui(unilavDaApplicare.fiscal_code);
  }, [recordCaricato, configCaricata, riservatiCaricati]);

  // Per tutti: la scheda ha righe di contratto? (i soli periodi, migrazione 79)
  function loadHaPeriodi() {
    supabase
      .rpc("staff_contratti_periodi", { p_staff_ids: [params.id] })
      .then(function(result) {
        if (!result.error) setHaPeriodi((result.data || []).length > 0);
      });
  }

  // Se la lettura fallisce non si sa se la scheda e' un Alias: la UniLav non
  // si applica e non si salva, altrimenti il nome vero finirebbe sulla scheda.
  function loadRiservati() {
    setRiservatiErrore(false);
    supabase
      .from("staff_dati_riservati")
      .select("*")
      .eq("staff_id", params.id)
      .maybeSingle()
      .then(function(result) {
        if (result.error) { setRiservatiErrore(true); return; }
        var r = result.data || null;
        setRiservati(r);
        if (r) {
          var copia = {};
          CAMPI_VERI.forEach(function(c) { copia[c.k] = r[c.k] || ""; });
          setVeri(copia);
        }
        setRiservatiCaricati(true);
      });
  }

  function loadContratti() {
    supabase
      .from("staff_contratti")
      .select("*")
      .eq("staff_id", params.id)
      .order("inizio", { ascending: false, nullsFirst: false })
      .then(function(result) {
        var righe = result.error ? [] : (result.data || []);
        setContratti(righe);
        // Le ferie da godere alla fine dell'ultimo contratto, per il riporto.
        var ultimo = righe[0];
        var anno = ultimo && ultimo.fine ? parseInt(ultimo.fine.slice(0, 4), 10) : new Date().getFullYear();
        supabase
          .rpc("stip_ferie_situazione", { p_staff_id: params.id, p_anno: anno })
          .then(function(res) {
            var r = !res.error && res.data && res.data[0] ? res.data[0] : null;
            setFerieResidue(r ? { anno: anno, residuo: r.residuo } : null);
          });
      });
  }

  // La paga in vigore (ultimo accordo): resta negli Stipendi, qui si legge
  // solo per proporre «replico le condizioni?».
  function loadPaga() {
    supabase
      .from("stip_profili")
      .select("tipo")
      .eq("staff_id", params.id)
      .then(function(result) {
        var prof = !result.error && result.data && result.data[0] ? result.data[0] : null;
        if (!prof || (prof.tipo !== "resort" && prof.tipo !== "campagna")) { setPaga({ tipo: null }); return; }
        var tabella = prof.tipo === "resort" ? "stip_stipendi_storico" : "stip_tariffe_storico";
        supabase
          .from(tabella)
          .select("*")
          .eq("staff_id", params.id)
          .order("valido_dal", { ascending: false })
          .limit(1)
          .then(function(res) {
            var s = !res.error && res.data && res.data[0] ? res.data[0] : null;
            setPaga({
              tipo: prof.tipo,
              valore: s ? (prof.tipo === "resort" ? s.importo_mensile : s.tariffa_oraria) : null,
              dal: s ? s.valido_dal : null
            });
          });
      });
  }

  function caricaTuttoStaff() {
    var pStaff = supabase
      .from("staff_members")
      .select("id, first_name, last_name, fiscal_code, is_active, is_extra, data_cessazione, staff_departments(name)")
      .order("last_name");
    // Super admin: i nomi veri delle schede Alias (agli altri zero righe).
    var pVeri = superAdmin
      ? supabase.from("staff_dati_riservati").select("staff_id, first_name, last_name")
      : Promise.resolve({ data: [] });
    return Promise.all([pStaff, pVeri]).then(function(res) {
      var lista = res[0].error ? [] : (res[0].data || []);
      var veriPer = {};
      (res[1].error ? [] : (res[1].data || [])).forEach(function(r) { veriPer[r.staff_id] = r; });
      lista.forEach(function(x) { x.nome_vero = veriPer[x.id] || null; });
      setTuttoStaff(lista);
      return lista;
    });
  }

  // Per riconoscere i doppioni: le schede Alias si confrontano col nome vero.
  function perConfronto(lista) {
    return lista.map(function(x) {
      if (!x.nome_vero) return x;
      var c = {};
      for (var k in x) c[k] = x[k];
      c.first_name = x.nome_vero.first_name || x.first_name;
      c.last_name = x.nome_vero.last_name || x.last_name;
      return c;
    });
  }

  function conTuttoStaff(fn) {
    if (tuttoStaff) { fn(tuttoStaff); return; }
    caricaTuttoStaff().then(fn);
  }

  function loadConfigOptions() {
    supabase
      .from("config_options")
      .select("*")
      .eq("is_active", true)
      .order("sort_order")
      .then(function(result) {
        if (result.error) { setConfigCaricata(true); return; }
        var data = result.data || [];
        var meals     = data.filter(function(o) { return o.category === "meal_type"; });
        var contracts = data.filter(function(o) { return o.category === "contract_type"; });
        var jobs      = data.filter(function(o) { return o.category === "job_title"; });
        setMealTypes(meals);
        setContractTypes(contracts);
        setJobTitles(jobs);
        if (meals.length > 0) setNewMeal(meals[0].value);
        setConfigCaricata(true);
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

  function loadStaffMember() {
    setLoading(true);
    supabase
      .from("staff_members")
      .select("*")
      .eq("id", params.id)
      .single()
      .then(function(result) {
        if (result.error) {
          alert("Dipendente non trovato");
          navigate("/staff");
          return;
        }
        var d = result.data;
        setForm({
          first_name:        d.first_name || "",
          last_name:         d.last_name || "",
          fiscal_code:       d.fiscal_code || "",
          phone:             d.phone || "",
          email:             d.email || "",
          address:           d.address || "",
          city:              d.city || "",
          birth_date:        d.birth_date || "",
          birth_place:       d.birth_place || "",
          department_id:     d.department_id ? d.department_id.toString() : "",
          job_title_value:   d.job_title_value || "",
          contract_type:     d.contract_type || "",
          hire_date:         d.hire_date || "",
          contract_end_date: d.contract_end_date || "",
          weekly_hours:      d.weekly_hours || 40,
          notes:             d.notes || "",
          is_active:         d.is_active !== false,
          is_extra:          d.is_extra === true
        });
        setContrattoIniziale({
          hire_date:         d.hire_date || "",
          contract_end_date: d.contract_end_date || "",
          contract_type:     d.contract_type || "",
          weekly_hours:      String(d.weekly_hours || 40)
        });
        setEraArchiviata(d.is_active === false && !d.data_cessazione);
        setRecordCaricato(true);
        loadAvailability(d.id);
        loadRepartiExtra(d.id);
        setLoading(false);
      });
  }

  function loadRepartiExtra(staffId) {
    supabase
      .from("staff_member_departments")
      .select("department_id")
      .eq("staff_id", staffId)
      .then(function(result) {
        if (result.error) return;
        var ids = (result.data || []).map(function(r) { return r.department_id; });
        setRepartiExtra(ids);
        setRepartiExtraIniziali(ids);
      });
  }

  function toggleRepartoExtra(deptId) {
    setRepartiExtra(function(prev) {
      if (prev.indexOf(deptId) !== -1) {
        return prev.filter(function(x) { return x !== deptId; });
      }
      var next = prev.slice();
      next.push(deptId);
      return next;
    });
  }

  // Scrive solo le differenze: toglie quelli rimossi, aggiunge quelli nuovi.
  function sincronizzaRepartiExtra(staffId, desiderati, fine) {
    var daTogliere = repartiExtraIniziali.filter(function(id) { return desiderati.indexOf(id) === -1; });
    var daAggiungere = desiderati.filter(function(id) { return repartiExtraIniziali.indexOf(id) === -1; });

    function passoAggiunta() {
      if (daAggiungere.length === 0) { fine(null); return; }
      var righe = daAggiungere.map(function(id) {
        return { staff_id: staffId, department_id: id };
      });
      supabase.from("staff_member_departments").insert(righe).then(function(res) {
        fine(res.error ? res.error : null);
      });
    }

    if (daTogliere.length === 0) { passoAggiunta(); return; }
    supabase
      .from("staff_member_departments")
      .delete()
      .eq("staff_id", staffId)
      .in("department_id", daTogliere)
      .then(function(res) {
        if (res.error) { fine(res.error); return; }
        passoAggiunta();
      });
  }

  function loadAvailability(staffId) {
    supabase
      .from("staff_availability")
      .select("*")
      .eq("staff_id", staffId)
      .order("day_of_week")
      .then(function(result) {
        if (!result.error) setAvailability(result.data || []);
      });
  }

  function handleChange(field, value) {
    setForm(function(prev) {
      var next = {};
      for (var k in prev) next[k] = prev[k];
      next[field] = value;
      return next;
    });
  }

  // ============================================================
  // LETTURA UNILAV
  // ============================================================

  function handleUnilavFile(e) {
    var file = e.target.files && e.target.files[0];
    e.target.value = "";
    if (!file) return;

    setUnilavLoading(true);
    setUnilavError(null);
    setUnilavInfo(null);
    setDuplicate(null);
    setProposte(null);
    setSimiliSalvataggio(null);
    setNuovaConfermata(false);
    setCessazioneRilevata(false);

    file.arrayBuffer().then(function(buffer) {
      return pdfjsLib.getDocument({ data: buffer }).promise;
    }).then(function(pdf) {
      var tasks = [];
      for (var i = 1; i <= pdf.numPages; i++) {
        tasks.push(
          pdf.getPage(i).then(function(page) {
            return page.getTextContent();
          })
        );
      }
      return Promise.all(tasks);
    }).then(function(contents) {
      var fullText = "";
      for (var i = 0; i < contents.length; i++) {
        var items = contents[i].items || [];
        for (var j = 0; j < items.length; j++) {
          fullText += items[j].str + " ";
        }
      }

      var parsed = parseUnilav(fullText);

      if (!parsed.fiscal_code && !parsed.last_name) {
        setUnilavLoading(false);
        setUnilavError("Non sono riuscito a riconoscere i dati. Verifica che sia una ricevuta UniLav in PDF (non una scansione).");
        return;
      }

      if (parsed.tipo_comunicazione === "cessazione") {
        setUnilavLoading(false);
        setCessazioneRilevata(true);
      } else {
        applyParsedData(parsed);
        checkDuplicate(parsed);
        setUnilavInfo(parsed);
        setUnilavLoading(false);
      }
    }).catch(function(err) {
      setUnilavLoading(false);
      setUnilavError("Errore nella lettura del PDF: " + (err && err.message ? err.message : "file non valido"));
    });
  }

  function applyParsedData(parsed) {
    var contractValue = "";
    var tip = (parsed.tipologia || "").toLowerCase();
    if (tip) {
      var i;
      if (tip.indexOf("indeterminato") !== -1) {
        for (i = 0; i < contractTypes.length; i++) {
          if (contractTypes[i].label.toLowerCase().indexOf("indeterminato") !== -1) {
            contractValue = contractTypes[i].value;
            break;
          }
        }
      } else if (tip.indexOf("determinato") !== -1) {
        for (i = 0; i < contractTypes.length; i++) {
          var lbl = contractTypes[i].label.toLowerCase();
          if (lbl.indexOf("determinato") !== -1 && lbl.indexOf("indeterminato") === -1) {
            contractValue = contractTypes[i].value;
            break;
          }
        }
      }
    }

    // Scheda Alias (78): nome, cognome e dati personali della UniLav NON
    // vanno nel modulo (diventerebbero visibili a tutti). Si mostrano accanto
    // ai dati veri e il super admin sceglie campo per campo cosa tenere.
    var schedaAlias = !!riservati;
    if (schedaAlias) {
      var letti = {};
      CAMPI_VERI.forEach(function(c) { letti[c.k] = parsed[c.k] || ""; });
      setUnilavVeri(letti);
    }
    var ore = parsed.ore_settimanali ? Math.round(parseFloat(String(parsed.ore_settimanali).replace(",", "."))) : 0;

    setForm(function(prev) {
      var next = {};
      for (var k in prev) next[k] = prev[k];
      if (!schedaAlias) {
        if (parsed.first_name)      next.first_name = parsed.first_name;
        if (parsed.last_name)       next.last_name = parsed.last_name;
        if (parsed.fiscal_code)     next.fiscal_code = parsed.fiscal_code;
        if (parsed.birth_date)      next.birth_date = parsed.birth_date;
        if (parsed.birth_place)     next.birth_place = parsed.birth_place;
        if (parsed.address)         next.address = parsed.address;
        if (parsed.city)            next.city = parsed.city;
      }
      // Rinnovo: la scheda prende i valori del contratto nuovo.
      if (ore > 0)                  next.weekly_hours = ore;
      if (parsed.hire_date)         next.hire_date = parsed.hire_date;
      // Indeterminato: senza «Data fine» la scadenza vecchia si svuota.
      if (parsed.contract_end_date || tip.indexOf("indeterminato") !== -1) next.contract_end_date = parsed.contract_end_date || "";
      if (contractValue)            next.contract_type = contractValue;
      return next;
    });
  }

  // Il codice fiscale si cerca con la funzione della 78: al super admin
  // risponde anche con le schede Alias (il CF sta nei dati veri); agli
  // altri come prima, sulle sole schede.
  function schedaDelCf(cf, escludi, fine) {
    supabase
      .rpc("dipendenti_da_codice_fiscale", { p_codici: [cf] })
      .then(function(result) {
        var righe = (result.error ? [] : (result.data || [])).filter(function(r) { return r.staff_id !== escludi; });
        if (righe.length === 0) { fine(null); return; }
        supabase
          .from("staff_members")
          .select("id, first_name, last_name, is_active")
          .eq("id", righe[0].staff_id)
          .single()
          .then(function(res) {
            if (res.error) { fine(null); return; }
            fine({ id: res.data.id, name: res.data.first_name + " " + res.data.last_name, is_active: res.data.is_active !== false, alias: righe[0].alias === true });
          });
      });
  }

  function checkDuplicate(parsed) {
    if (parsed.fiscal_code) {
      schedaDelCf(parsed.fiscal_code, null, function(d) {
        if (d) {
          setDuplicate({ id: d.id, name: d.name, is_active: d.is_active, byName: false, alias: d.alias });
        } else {
          proponiSchedeEsistenti(parsed);
        }
      });
    } else {
      proponiSchedeEsistenti(parsed);
    }
  }

  // Nessuno ha questo codice fiscale: prima di creare una scheda nuova
  // si propongono i nomi simili e le schede inserite a mano (senza
  // codice fiscale), che possono essere la stessa persona scritta male.
  function proponiSchedeEsistenti(parsed) {
    conTuttoStaff(function(lista) {
      var simili = cercaSimili(parsed.first_name, parsed.last_name, perConfronto(lista));
      var idSimili = simili.map(function(x) { return x.id; });
      // Le schede Alias non hanno il CF sulla scheda ma non sono provvisorie.
      var provvisorie = lista.filter(function(x) {
        return !x.fiscal_code && !x.nome_vero && idSimili.indexOf(x.id) === -1;
      });
      if (simili.length === 0 && provvisorie.length === 0) return;
      setProposte({ simili: simili, provvisorie: provvisorie });
    });
  }

  function completaConUnilav(staffId) {
    navigate("/staff/" + staffId + "/modifica", { state: { unilav: unilavInfo } });
  }

  // In modifica con UniLav: il codice fiscale appartiene gia' a un'altra scheda?
  function controllaCfAltrui(cf) {
    if (!cf) { setCfAltrui(null); return; }
    schedaDelCf(cf, params.id, function(d) {
      setCfAltrui(d ? { id: d.id, name: d.name } : null);
    });
  }

  function etichettePersona(x) {
    var st = statoArchivio(x);
    return (
      <span>
        {x.is_extra && <span className="ml-2 text-xs bg-amber-100 text-amber-700 px-2 py-0.5 rounded-full">Extra</span>}
        {st === "archiviato" && <span className="ml-2 text-xs bg-gray-100 text-gray-500 px-2 py-0.5 rounded-full">Archiviato</span>}
        {st === "cessato" && <span className="ml-2 text-xs bg-gray-100 text-gray-500 px-2 py-0.5 rounded-full">Cessato</span>}
      </span>
    );
  }

  function rigaPersona(x, conCompleta) {
    return (
      <div key={x.id} className="flex items-center gap-2 py-2 border-b border-amber-100 flex-wrap">
        <div className="flex-1 min-w-0">
          <span className="text-sm font-medium text-gray-900">{x.last_name} {x.first_name}</span>
          {etichettePersona(x)}
          <div className="text-xs text-gray-500">
            {x.staff_departments ? x.staff_departments.name : "senza reparto"}
            {!x.fiscal_code && " - senza codice fiscale"}
          </div>
        </div>
        {conCompleta && !x.fiscal_code && (
          <button
            onClick={function() { completaConUnilav(x.id); }}
            className="bg-amber-600 text-white px-3 py-1.5 rounded-lg text-sm hover:bg-amber-700 transition-colors">
            Completa con questa UniLav
          </button>
        )}
        <button
          onClick={function() { navigate("/staff/" + x.id); }}
          className="border border-amber-300 text-amber-700 px-3 py-1.5 rounded-lg text-sm hover:bg-amber-100 transition-colors">
          Apri la scheda
        </button>
      </div>
    );
  }

  function getMealLabel(value) {
    var found = mealTypes.find(function(m) { return m.value === value; });
    return found ? found.label : value;
  }

  function addAvailability() {
    if (!isEdit) {
      alert("Salva prima il dipendente, poi potrai aggiungere la disponibilita.");
      return;
    }
    if (!newMeal) {
      alert("Seleziona un turno.");
      return;
    }
    var dayNum = parseInt(newDay, 10);
    var exists = availability.find(function(a) {
      return a.day_of_week === dayNum && a.meal_type === newMeal;
    });
    if (exists) {
      alert("Questa combinazione giorno/turno esiste gia.");
      return;
    }
    supabase
      .from("staff_availability")
      .insert({ staff_id: params.id, day_of_week: dayNum, meal_type: newMeal })
      .select()
      .then(function(result) {
        if (result.error) {
          alert("Errore: " + result.error.message);
        } else {
          setAvailability(function(prev) { return prev.concat(result.data); });
        }
      });
  }

  function removeAvailability(availId) {
    supabase
      .from("staff_availability")
      .delete()
      .eq("id", availId)
      .then(function(result) {
        if (result.error) {
          alert("Errore: " + result.error.message);
        } else {
          setAvailability(function(prev) { return prev.filter(function(a) { return a.id !== availId; }); });
        }
      });
  }

  // ============================================================
  // CONTRATTI (migrazione 79): cosa succede allo storico salvando.
  // Solo il super admin scrive in staff_contratti.
  //   nuovo          nessuna riga: la prima, dalla UniLav o dalla scheda
  //   stesso         UniLav con lo stesso inizio dell'ultimo: lo aggiorna
  //   proroga        inizio dentro l'ultimo: la fine si sposta
  //   trasformazione inizio dentro l'ultimo, indeterminato: l'ultimo
  //                  finisce il giorno prima, ne comincia uno senza fine
  //   rinnovo        inizio dopo la fine dell'ultimo: riga nuova
  //   vecchia        UniLav piu' vecchia dell'ultimo: lo storico non cambia
  //   allinea        senza UniLav, date o tipo cambiati a mano: l'ultimo
  //                  si allinea alla scheda
  // ============================================================
  function eIndeterminato(valore) {
    if (!valore) return false;
    var c = contractTypes.find(function(t) { return t.value === valore; });
    var testo = ((c ? c.label : "") + " " + valore).toLowerCase();
    return testo.indexOf("indeterminato") !== -1;
  }

  function pianoContratto() {
    if (!superAdmin || contratti === null) return null;
    var s = form.hire_date || "";
    var ultimo = contratti[0] || null;
    var conUnilav = !!(unilavInfo && unilavInfo.tipo_comunicazione === "assunzione");
    if (!ultimo) {
      if (!s && !form.contract_end_date) return null;
      if (!s) return null;
      return { tipo: "nuovo" };
    }
    if (!conUnilav) {
      if (!contrattoIniziale) return null;
      var cambiato = form.hire_date !== contrattoIniziale.hire_date
        || form.contract_end_date !== contrattoIniziale.contract_end_date
        || form.contract_type !== contrattoIniziale.contract_type
        || String(form.weekly_hours) !== contrattoIniziale.weekly_hours;
      return cambiato ? { tipo: "allinea", ultimo: ultimo } : null;
    }
    if (!s) return null;
    if (ultimo.inizio && s < ultimo.inizio) return { tipo: "vecchia", ultimo: ultimo };
    if (s === ultimo.inizio) return { tipo: "stesso", ultimo: ultimo };
    if (ultimo.fine && s > ultimo.fine) return { tipo: "rinnovo", ultimo: ultimo };
    if (eIndeterminato(form.contract_type)) return { tipo: "trasformazione", ultimo: ultimo };
    return { tipo: "proroga", ultimo: ultimo };
  }

  function rigaContratto(staffId, origine) {
    return {
      staff_id: staffId,
      inizio: form.hire_date || null,
      fine: form.contract_end_date || null,
      tipo: form.contract_type || null,
      qualifica: unilavInfo && unilavInfo.qualifica ? unilavInfo.qualifica : null,
      ore: form.weekly_hours ? parseInt(form.weekly_hours, 10) : null,
      protocollo: unilavInfo && unilavInfo.protocollo ? unilavInfo.protocollo : null,
      origine: origine
    };
  }

  // Dopo il salvataggio della scheda: Alias, dati veri, contratti, paga.
  // Ogni passo dice il suo errore; la scheda resta salvata comunque.
  function passiSuperAdmin(targetId, piano) {
    var errori = [];
    var catena = Promise.resolve();
    function passo(descrizione, fn) {
      catena = catena.then(function() {
        return fn().then(function(res) {
          if (res && res.error) errori.push(descrizione + ": " + res.error.message);
        });
      });
    }
    if (!superAdmin) return Promise.resolve(errori);

    if (!isEdit && aliasNuovo.nome.trim() && aliasNuovo.cognome.trim()) {
      passo("Alias non messo", function() {
        return supabase.rpc("dipendente_metti_alias", { p_staff_id: targetId, p_nome: aliasNuovo.nome, p_cognome: aliasNuovo.cognome });
      });
    }

    if (isEdit && riservati && veri) {
      var cambi = {};
      var nCambi = 0;
      CAMPI_VERI.forEach(function(c) {
        var nuovo = String(veri[c.k] || "").trim();
        if (nuovo !== String(riservati[c.k] || "")) { cambi[c.k] = nuovo || null; nCambi++; }
      });
      if (nCambi > 0) {
        passo("Dati veri non aggiornati", function() {
          return supabase.from("staff_dati_riservati").update(cambi).eq("staff_id", targetId);
        });
      }
    }

    var origine = unilavInfo && unilavInfo.tipo_comunicazione === "assunzione" ? "unilav" : "manuale";
    if (piano && piano.tipo === "nuovo") {
      passo("Contratto non registrato", function() {
        return supabase.from("staff_contratti").insert(rigaContratto(targetId, origine));
      });
    }
    if (piano && (piano.tipo === "stesso" || piano.tipo === "proroga" || piano.tipo === "allinea")) {
      var agg = {
        fine: form.contract_end_date || null,
        tipo: form.contract_type || null,
        ore: form.weekly_hours ? parseInt(form.weekly_hours, 10) : null
      };
      if (piano.tipo === "allinea") agg.inizio = form.hire_date || null;
      if (unilavInfo && unilavInfo.protocollo) agg.protocollo = unilavInfo.protocollo;
      if (unilavInfo && unilavInfo.qualifica) agg.qualifica = unilavInfo.qualifica;
      passo("Contratto non aggiornato", function() {
        return supabase.from("staff_contratti").update(agg).eq("id", piano.ultimo.id);
      });
    }
    if (piano && piano.tipo === "trasformazione") {
      passo("Contratto precedente non chiuso", function() {
        return supabase.from("staff_contratti").update({ fine: giornoPrima(form.hire_date) }).eq("id", piano.ultimo.id);
      });
      passo("Contratto nuovo non registrato", function() {
        return supabase.from("staff_contratti").insert(rigaContratto(targetId, origine));
      });
    }
    if (piano && piano.tipo === "rinnovo") {
      passo("Contratto nuovo non registrato", function() {
        var riga = rigaContratto(targetId, origine);
        riga.ferie_riportate = parseFloat(String(ferieRiporto).replace(",", "."));
        return supabase.from("staff_contratti").insert(riga);
      });
    }

    if (piano && (piano.tipo === "rinnovo" || piano.tipo === "trasformazione") && pagaScelta === "nuova" && paga && paga.tipo) {
      var importo = parseFloat(String(pagaNuova).replace(",", "."));
      passo("Paga nuova non registrata", function() {
        if (paga.tipo === "resort") {
          return supabase.from("stip_stipendi_storico").insert({ staff_id: targetId, importo_mensile: importo, valido_dal: pagaValidaDal(form.hire_date, paga.dal), note: "Rinnovo del contratto" });
        }
        return supabase.from("stip_tariffe_storico").insert({ staff_id: targetId, tariffa_oraria: importo, valido_dal: pagaValidaDal(form.hire_date, paga.dal), note: "Rinnovo del contratto" });
      });
    }

    return catena.then(function() { return errori; });
  }

  function handleSubmit() {
    // Lo storico dei contratti rifiuterebbe queste date dopo che la scheda e'
    // gia' salvata: ci si ferma prima. Chi non puo' cambiarle non si blocca.
    if (!contrattoBloccato && form.hire_date && form.contract_end_date && form.contract_end_date < form.hire_date) {
      alert("La scadenza del contratto (" + formatIsoToIt(form.contract_end_date) + ") viene prima della data di assunzione (" + formatIsoToIt(form.hire_date) + "). Correggi le date; se il contratto è a tempo indeterminato, svuota la scadenza. Non ho salvato niente.");
      return;
    }
    var piano = pianoContratto();
    if (piano && piano.tipo === "rinnovo") {
      var f = parseFloat(String(ferieRiporto).replace(",", "."));
      if (String(ferieRiporto).trim() === "" || isNaN(f) || f < 0) {
        alert("Rinnovo del contratto: scrivi quanti giorni di ferie riporti nel contratto nuovo (anche 0).");
        return;
      }
    }
    if (piano && (piano.tipo === "rinnovo" || piano.tipo === "trasformazione") && pagaScelta === "nuova") {
      var p = parseFloat(String(pagaNuova).replace(",", "."));
      if (isNaN(p) || p <= 0) {
        alert("Scrivi la paga nuova, oppure scegli «Replico le condizioni».");
        return;
      }
    }
    if (!isEdit && superAdmin && (aliasNuovo.nome.trim() !== "") !== (aliasNuovo.cognome.trim() !== "")) {
      alert("Alias: scrivi sia il nome sia il cognome, oppure lascia vuoti tutti e due.");
      return;
    }
    // Un trattino o un'iniziale non sono un nome: senza nome e cognome veri
    // il programma non riconosce la persona quando arriva la sua UniLav.
    if (!haLettereSufficienti(form.first_name) || !haLettereSufficienti(form.last_name)) {
      alert("Nome e Cognome sono obbligatori e devono avere almeno due lettere ciascuno. Un trattino o un'iniziale non bastano: senza il nome vero il programma non riconosce la persona quando arriva la sua UniLav.");
      return;
    }
    if (!isEdit && !nuovaConfermata) {
      setSaving(true);
      conTuttoStaff(function(lista) {
        var simili = cercaSimili(form.first_name, form.last_name, perConfronto(lista));
        if (simili.length > 0) {
          setSaving(false);
          setSimiliSalvataggio(simili);
          return;
        }
        eseguiSalvataggio();
      });
      return;
    }
    eseguiSalvataggio();
  }

  function salvaComunque() {
    setNuovaConfermata(true);
    setSimiliSalvataggio(null);
    eseguiSalvataggio();
  }

  function eseguiSalvataggio() {
    setSaving(true);

    var payload = {
      first_name:        form.first_name.trim(),
      last_name:         form.last_name.trim(),
      fiscal_code:       form.fiscal_code.trim() || null,
      phone:             form.phone.trim() || null,
      email:             form.email.trim() || null,
      address:           form.address.trim() || null,
      city:              form.city.trim() || null,
      birth_date:        form.birth_date || null,
      birth_place:       form.birth_place.trim() || null,
      department_id:     form.department_id ? parseInt(form.department_id, 10) : null,
      job_title_value:   form.job_title_value || null,
      contract_type:     form.contract_type || null,
      hire_date:         form.hire_date || null,
      contract_end_date: form.contract_end_date || null,
      weekly_hours:      form.weekly_hours ? parseInt(form.weekly_hours, 10) : 40,
      notes:             form.notes.trim() || null,
      is_active:         form.is_active,
      is_extra:          form.is_extra
    };

    // Il piano dei contratti si fissa prima di salvare la scheda.
    var piano = pianoContratto();
    // Proroga: e' lo stesso contratto, la scheda tiene il suo inizio.
    if (piano && piano.tipo === "proroga" && piano.ultimo.inizio) payload.hire_date = piano.ultimo.inizio;

    var query = isEdit
      ? supabase.from("staff_members").update(payload).eq("id", params.id)
      : supabase.from("staff_members").insert(payload).select().single();

    query.then(function(result) {
      if (result.error) {
        setSaving(false);
        alert("Errore nel salvataggio: " + result.error.message);
        return;
      }
      var targetId = isEdit ? params.id : result.data.id;
      // Il reparto principale non finisce mai fra gli aggiuntivi.
      var principale = payload.department_id;
      var desiderati = repartiExtra.filter(function(id) { return id !== principale; });
      sincronizzaRepartiExtra(targetId, desiderati, function(err) {
        if (err) {
          alert("Dipendente salvato, ma i reparti aggiuntivi non sono stati aggiornati: " + err.message);
        }
        passiSuperAdmin(targetId, piano).then(function(errori) {
          setSaving(false);
          if (errori.length > 0) {
            alert("Dipendente salvato, ma:\n- " + errori.join("\n- "));
          }
          navigate("/staff/" + targetId);
        });
      });
    });
  }

  if (!canManage) {
    return (
      <div className="text-center py-16 text-gray-400">
        <p>Non hai i permessi per accedere a questa pagina.</p>
      </div>
    );
  }

  if (loading) {
    return (
      <div className="flex items-center justify-center h-64">
        <div className="text-wine-600">Caricamento...</div>
      </div>
    );
  }

  // Chi non e' super admin non scrive nei contratti: se la scheda ne ha,
  // tipo, ore e date restano come sono (decisione del 18/12, domanda 11).
  var contrattoBloccato = isEdit && !superAdmin && haPeriodi;
  var piano = pianoContratto();

  return (
    <div className="max-w-3xl mx-auto">

      <div className="flex items-center gap-3 mb-6">
        <button
          onClick={function() { navigate(isEdit ? "/staff/" + params.id : "/staff"); }}
          className="p-2 hover:bg-gray-100 rounded-lg transition-colors"
        >
          <ArrowLeft size={20} className="text-gray-600" />
        </button>
        <div className="flex items-center gap-3">
          <div className="bg-wine-100 p-2 rounded-lg">
            <UserPlus className="text-wine-700" size={20} />
          </div>
          <h1 className="text-2xl font-bold text-gray-900">
            {isEdit ? "Modifica dipendente" : "Nuovo dipendente"}
          </h1>
        </div>
      </div>

      <div className="space-y-6">

        {/* Compilazione automatica da UniLav — solo in inserimento */}
        {!isEdit && (
          <div className="bg-white rounded-xl border border-wine-200 p-6">
            <div className="flex items-center gap-2 mb-2">
              <FileText size={18} className="text-wine-600" />
              <h2 className="font-semibold text-gray-800">Compilazione automatica da UniLav</h2>
            </div>
            <p className="text-sm text-gray-500 mb-4">
              Carica il PDF della ricevuta di Comunicazione Obbligatoria (UniLav) di
              <strong> assunzione</strong>: il modulo si precompila da solo e potrai controllare
              e correggere tutto prima di salvare. Se carichi una UniLav di cessazione te lo dico
              e ti mando alla pagina giusta.
            </p>

            <label className="inline-flex items-center gap-2 bg-wine-700 text-white px-4 py-2.5 rounded-lg hover:bg-wine-800 transition-colors font-medium text-sm cursor-pointer">
              <FileText size={16} />
              {unilavLoading ? "Lettura in corso..." : "Carica PDF UniLav"}
              <input type="file" accept="application/pdf" className="hidden"
                onChange={handleUnilavFile} disabled={unilavLoading} />
            </label>

            {unilavError && (
              <div className="mt-4 p-3 bg-red-50 border border-red-200 rounded-lg text-sm text-red-700">
                {unilavError}
              </div>
            )}

            {/* CESSAZIONE — non si registra qui: si indirizza alla pagina dedicata */}
            {cessazioneRilevata && (
              <div className="mt-4 p-4 bg-blue-50 border border-blue-300 rounded-lg">
                <div className="flex items-start gap-2">
                  <UserX size={18} className="text-blue-600 mt-0.5 flex-shrink-0" />
                  <div className="flex-1">
                    <p className="text-sm font-medium text-blue-800">
                      Questa e&rsquo; una UniLav di cessazione, non di assunzione
                    </p>
                    <p className="text-sm text-blue-700 mt-1">
                      Le cessazioni si registrano nella pagina dedicata, dove vengono salvati
                      anche motivo, numero di protocollo e scadenza prevista del contratto.
                    </p>
                    <div className="flex gap-2 mt-3 flex-wrap">
                      <button
                        onClick={function() { navigate("/staff/cessazione"); }}
                        className="bg-blue-600 text-white px-3 py-1.5 rounded-lg text-sm hover:bg-blue-700 transition-colors">
                        Vai a Cessazione dipendente
                      </button>
                      <button
                        onClick={function() { setCessazioneRilevata(false); }}
                        className="border border-gray-300 text-gray-700 px-3 py-1.5 rounded-lg text-sm hover:bg-gray-50 transition-colors">
                        Annulla
                      </button>
                    </div>
                  </div>
                </div>
              </div>
            )}

            {/* DUPLICATO IN ASSUNZIONE */}
            {duplicate && (
              <div className="mt-4 p-4 bg-amber-50 border border-amber-300 rounded-lg">
                <div className="flex items-start gap-2">
                  <AlertTriangle size={18} className="text-amber-600 mt-0.5 flex-shrink-0" />
                  <div className="flex-1">
                    <p className="text-sm font-medium text-amber-800">
                      {duplicate.byName
                        ? "Attenzione: esiste gia' un dipendente con lo stesso nome"
                        : "Attenzione: questo codice fiscale e' gia' in anagrafica"}
                    </p>
                    <p className="text-sm text-amber-700 mt-1">
                      {duplicate.name}
                      {duplicate.alias && " (scheda Alias: il codice fiscale e' nei dati veri)"}
                      {!duplicate.is_active && " (attualmente non attivo)"}
                      {". Se e' la stessa persona, conviene aggiornare la sua scheda invece di crearne una nuova."}
                      {" Se e' un contratto nuovo (rinnovo, proroga, trasformazione), carica questa UniLav nella sua scheda: lo storico dei contratti la registra."}
                    </p>
                    <div className="flex gap-2 mt-3 flex-wrap">
                      <button
                        onClick={function() { completaConUnilav(duplicate.id); }}
                        className="bg-wine-700 text-white px-3 py-1.5 rounded-lg text-sm hover:bg-wine-800 transition-colors">
                        Carica questa UniLav nella sua scheda
                      </button>
                      <button
                        onClick={function() { navigate("/staff/" + duplicate.id + "/modifica"); }}
                        className="bg-amber-600 text-white px-3 py-1.5 rounded-lg text-sm hover:bg-amber-700 transition-colors">
                        Apri la scheda esistente
                      </button>
                      <button
                        onClick={function() { setDuplicate(null); setNuovaConfermata(true); }}
                        className="border border-amber-300 text-amber-700 px-3 py-1.5 rounded-lg text-sm hover:bg-amber-100 transition-colors">
                        Ignora e crea comunque
                      </button>
                    </div>
                  </div>
                </div>
              </div>
            )}

            {/* SCHEDE ESISTENTI CHE POTREBBERO ESSERE LUI (30/10/2026) */}
            {proposte && !duplicate && (
              <div className="mt-4 p-4 bg-amber-50 border border-amber-300 rounded-lg">
                <div className="flex items-start gap-2">
                  <AlertTriangle size={18} className="text-amber-600 mt-0.5 flex-shrink-0" />
                  <div className="flex-1 min-w-0">
                    <p className="text-sm font-medium text-amber-800">
                      Prima di creare una scheda nuova: e&rsquo; gia&rsquo; in anagrafica?
                    </p>
                    <p className="text-sm text-amber-700 mt-1">
                      Nessuna scheda ha questo codice fiscale. Se la persona era gia&rsquo; stata
                      inserita a mano (per esempio per darle i turni), completa quella scheda con la
                      UniLav: diventa la scheda ufficiale e si tiene i turni gia&rsquo; assegnati.
                    </p>
                    {proposte.simili.length > 0 && (
                      <div className="mt-3">
                        <p className="text-xs font-semibold text-amber-800 uppercase tracking-wide">Nomi simili</p>
                        {proposte.simili.map(function(x) { return rigaPersona(x, true); })}
                      </div>
                    )}
                    {proposte.provvisorie.length > 0 && (
                      <div className="mt-3">
                        <p className="text-xs font-semibold text-amber-800 uppercase tracking-wide">
                          Altre schede senza codice fiscale (inserite a mano)
                        </p>
                        <div className="max-h-64 overflow-y-auto">
                          {proposte.provvisorie.map(function(x) { return rigaPersona(x, true); })}
                        </div>
                      </div>
                    )}
                    <button
                      onClick={function() { setProposte(null); setNuovaConfermata(true); }}
                      className="mt-3 border border-amber-300 text-amber-700 px-3 py-1.5 rounded-lg text-sm hover:bg-amber-100 transition-colors">
                      Nessuna di queste: e&rsquo; una persona nuova
                    </button>
                  </div>
                </div>
              </div>
            )}

            {/* CONFERMA ASSUNZIONE */}
            {unilavInfo && unilavInfo.tipo_comunicazione === "assunzione" && !duplicate && !proposte && (
              <div className="mt-4 p-3 bg-green-50 border border-green-200 rounded-lg">
                <p className="text-sm text-green-800 flex items-center gap-2">
                  <CheckCircle size={16} className="flex-shrink-0" />
                  Dati letti e inseriti nel modulo. Controllali e completa i campi mancanti.
                </p>
              </div>
            )}

            {/* DATI INDICATIVI */}
            {unilavInfo && unilavInfo.tipo_comunicazione === "assunzione" && (
              <div className="mt-4 p-4 bg-gray-50 border border-gray-200 rounded-lg">
                <p className="text-xs font-semibold text-gray-500 uppercase tracking-wide mb-2">
                  Dati indicativi dalla UniLav (solo riferimento, non salvati)
                </p>
                <div className="text-sm text-gray-600 space-y-1">
                  {unilavInfo.tipo_lavorazione && (
                    <p><span className="text-gray-400">Tipo lavorazione:</span> {unilavInfo.tipo_lavorazione}</p>
                  )}
                  {unilavInfo.qualifica && (
                    <p><span className="text-gray-400">Qualifica:</span> {unilavInfo.qualifica}</p>
                  )}
                  {unilavInfo.giornate_previste && (
                    <p><span className="text-gray-400">Giornate previste:</span> {unilavInfo.giornate_previste}</p>
                  )}
                  {unilavInfo.ore_settimanali && (
                    <p><span className="text-gray-400">Ore settimanali medie:</span> {unilavInfo.ore_settimanali}</p>
                  )}
                  {unilavInfo.retribuzione && (
                    <p><span className="text-gray-400">Retribuzione dichiarata:</span> {unilavInfo.retribuzione}</p>
                  )}
                </div>
              </div>
            )}
          </div>
        )}

        {isEdit && riservatiErrore && (
          <div className="bg-red-50 border border-red-300 rounded-xl p-4">
            <p className="text-sm font-medium text-red-800 flex items-center gap-2">
              <AlertTriangle size={16} className="flex-shrink-0" />
              Non riesco a leggere i dati riservati di questa scheda
            </p>
            <p className="text-sm text-red-700 mt-1">
              Non so se è una scheda Alias, quindi non si può salvare: il nome vero potrebbe diventare visibile a tutti.
            </p>
            <button onClick={loadRiservati}
              className="mt-3 border border-red-300 text-red-700 px-3 py-1.5 rounded-lg text-sm hover:bg-red-100 transition-colors">
              Riprova
            </button>
          </div>
        )}

        {/* Scheda provvisoria completata con la UniLav (30/10/2026) */}
        {isEdit && unilavApplicata && (
          <div className="bg-green-50 border border-green-200 rounded-xl p-4">
            <p className="text-sm font-medium text-green-800 flex items-center gap-2">
              <CheckCircle size={16} className="flex-shrink-0" />
              Dati della UniLav inseriti in questa scheda
            </p>
            <p className="text-sm text-green-700 mt-1">
              Controlla i campi e premi &laquo;Salva modifiche&raquo;. I turni gia&rsquo; assegnati
              restano collegati.
              {eraArchiviata && " La scheda era archiviata: salvando torna attiva."}
              {form.is_extra && " E' segnata come Extra: togli la spunta se ora ha un contratto."}
            </p>
          </div>
        )}
        {isEdit && cfAltrui && (
          <div className="bg-amber-50 border border-amber-300 rounded-xl p-4">
            <p className="text-sm font-medium text-amber-800 flex items-center gap-2">
              <AlertTriangle size={16} className="flex-shrink-0" />
              Questo codice fiscale e&rsquo; gia&rsquo; sulla scheda di {cfAltrui.name}
            </p>
            <p className="text-sm text-amber-700 mt-1">
              Probabilmente quella e&rsquo; la scheda ufficiale e questa e&rsquo; il doppione. In quel caso
              non salvare: apri questa scheda ed eliminala (se non ha storia) o archiviala.
            </p>
            <button
              onClick={function() { navigate("/staff/" + cfAltrui.id); }}
              className="mt-3 border border-amber-300 text-amber-700 px-3 py-1.5 rounded-lg text-sm hover:bg-amber-100 transition-colors">
              Apri la scheda di {cfAltrui.name}
            </button>
          </div>
        )}

        {/* Dati veri di una scheda Alias (migrazione 78): solo super admin.
            Con la UniLav, accanto a ogni campo il valore letto: si sceglie
            campo per campo cosa tenere. */}
        {isEdit && superAdmin && riservati && veri && (
          <div className="bg-white rounded-xl border border-purple-200 p-6">
            <div className="flex items-center gap-2 mb-1">
              <UserX size={18} className="text-purple-600" />
              <h2 className="font-semibold text-gray-800">Dati veri (li vedi solo tu)</h2>
            </div>
            <p className="text-sm text-gray-500 mb-4">
              Questa scheda ha l'Alias «{form.first_name} {form.last_name}»: tutti gli altri vedono solo quello.
              {unilavVeri && " La UniLav non ha toccato nome e dati personali della scheda: qui sotto, dove la UniLav dice altro, scegli cosa tenere."}
            </p>
            <div className="space-y-3">
              {CAMPI_VERI.map(function(c) {
                var letto = unilavVeri ? String(unilavVeri[c.k] || "") : "";
                var diverso = letto !== "" && letto !== String(veri[c.k] || "");
                return (
                  <div key={c.k} className="grid grid-cols-1 sm:grid-cols-3 gap-2 items-center">
                    <label className="text-sm text-gray-600">{c.label}</label>
                    <input type={c.data ? "date" : "text"} value={veri[c.k]}
                      onChange={function(e) {
                        var v = e.target.value;
                        setVeri(function(prev) { var n = {}; for (var k in prev) n[k] = prev[k]; n[c.k] = v; return n; });
                      }}
                      className={"border rounded-lg px-3 py-2 text-sm " + (veri[c.k] ? "border-gray-200" : "border-red-300")}
                      placeholder="manca" />
                    <div className="text-sm">
                      {diverso && (
                        <button type="button"
                          onClick={function() { setVeri(function(prev) { var n = {}; for (var k in prev) n[k] = prev[k]; n[c.k] = letto; return n; }); }}
                          className="border border-purple-300 text-purple-700 px-2 py-1 rounded-lg text-xs hover:bg-purple-50 text-left">
                          UniLav: {c.data ? formatIsoToIt(letto) : letto} — usa questo
                        </button>
                      )}
                      {unilavVeri && letto !== "" && !diverso && (
                        <span className="text-xs text-green-700">uguale alla UniLav</span>
                      )}
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
        )}

        {/* Dati anagrafici */}
        <div className="bg-white rounded-xl border border-gray-200 p-6">
          <div className="flex items-center gap-2 mb-4">
            <UserPlus size={18} className="text-wine-600" />
            <h2 className="font-semibold text-gray-800">Dati anagrafici</h2>
          </div>
          {/* Alias in inserimento (decisione del 16/12): si salva la scheda
              coi dati veri e subito dopo si mette l'Alias. */}
          {!isEdit && superAdmin && (
            <div className="mb-4 p-4 bg-purple-50 border border-purple-200 rounded-lg">
              <p className="text-sm font-medium text-purple-900">Alias (facoltativo, lo vedi solo tu)</p>
              <p className="text-xs text-purple-700 mt-1 mb-3">
                Se lo scrivi, la scheda mostrerà a tutti questo nome; nome vero, codice fiscale, nascita, indirizzo
                ed email li vedrai solo tu. L'Alias poi non si toglie, si può solo cambiare.
              </p>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <input type="text" value={aliasNuovo.nome} placeholder="Nome dell'Alias"
                  onChange={function(e) { setAliasNuovo({ nome: e.target.value, cognome: aliasNuovo.cognome }); }}
                  className="w-full border border-purple-200 rounded-lg px-3 py-2 text-sm" />
                <input type="text" value={aliasNuovo.cognome} placeholder="Cognome dell'Alias"
                  onChange={function(e) { setAliasNuovo({ nome: aliasNuovo.nome, cognome: e.target.value }); }}
                  className="w-full border border-purple-200 rounded-lg px-3 py-2 text-sm" />
              </div>
            </div>
          )}
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Nome *</label>
              <input type="text" value={form.first_name}
                onChange={function(e) { handleChange("first_name", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                placeholder="Mario" />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Cognome *</label>
              <input type="text" value={form.last_name}
                onChange={function(e) { handleChange("last_name", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                placeholder="Rossi" />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Codice Fiscale</label>
              <input type="text" value={form.fiscal_code}
                onChange={function(e) { handleChange("fiscal_code", e.target.value.toUpperCase()); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300 font-mono"
                placeholder="RSSMRA80A01H501Z" maxLength={16} />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Data di nascita</label>
              <input type="date" value={form.birth_date}
                onChange={function(e) { handleChange("birth_date", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300" />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Luogo di nascita</label>
              <input type="text" value={form.birth_place}
                onChange={function(e) { handleChange("birth_place", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                placeholder="Napoli" />
            </div>
          </div>
        </div>

        {/* Contatti */}
        <div className="bg-white rounded-xl border border-gray-200 p-6">
          <div className="flex items-center gap-2 mb-4">
            <Phone size={18} className="text-wine-600" />
            <h2 className="font-semibold text-gray-800">Contatti</h2>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Telefono</label>
              <input type="tel" value={form.phone}
                onChange={function(e) { handleChange("phone", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                placeholder="+39 333 1234567" />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Email personale</label>
              <input type="email" value={form.email}
                onChange={function(e) { handleChange("email", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                placeholder="mario.rossi@email.it" />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Indirizzo</label>
              <input type="text" value={form.address}
                onChange={function(e) { handleChange("address", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                placeholder="Via Roma 1" />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Citta</label>
              <input type="text" value={form.city}
                onChange={function(e) { handleChange("city", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                placeholder="Napoli" />
            </div>
          </div>
        </div>

        {/* Ruolo e Reparto */}
        <div className="bg-white rounded-xl border border-gray-200 p-6">
          <div className="flex items-center gap-2 mb-4">
            <Briefcase size={18} className="text-wine-600" />
            <h2 className="font-semibold text-gray-800">Ruolo e Reparto</h2>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Reparto</label>
              <select value={form.department_id}
                onChange={function(e) { handleChange("department_id", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300">
                <option value="">— Seleziona reparto —</option>
                {departments.map(function(d) {
                  return <option key={d.id} value={d.id.toString()}>{d.name}</option>;
                })}
              </select>
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Mansione</label>
              <select value={form.job_title_value}
                onChange={function(e) { handleChange("job_title_value", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300">
                <option value="">— Seleziona mansione —</option>
                {jobTitles.map(function(j) {
                  return <option key={j.id} value={j.value}>{j.label}</option>;
                })}
              </select>
            </div>
          </div>

          {/* Reparti aggiuntivi (migrazione 45) */}
          <div className="mt-4">
            <label className="block text-sm font-medium text-gray-700 mb-1">Collabora anche con</label>
            <p className="text-xs text-gray-500 mb-2">
              Comparira nella disponibilita di questi reparti nella pagina Turni, oltre al suo reparto
              principale. Il turno appartiene sempre al reparto in cui viene creato. Puoi sceglierne
              quanti vuoi.
            </p>
            {!form.department_id && (
              <p className="text-sm text-gray-400">Scegli prima il reparto principale.</p>
            )}
            {form.department_id && (
              <div className="flex flex-wrap gap-2">
                {departments.filter(function(d) {
                  return d.is_active !== false && d.id.toString() !== form.department_id;
                }).map(function(d) {
                  var attivo = repartiExtra.indexOf(d.id) !== -1;
                  return (
                    <button
                      key={d.id}
                      type="button"
                      onClick={function() { toggleRepartoExtra(d.id); }}
                      className={"px-3 py-2 rounded-lg text-sm border transition-colors flex items-center gap-2 " + (attivo ? "bg-wine-700 text-white border-wine-700" : "bg-white border-gray-200 text-gray-600 hover:bg-gray-50")}
                    >
                      <span className="w-2.5 h-2.5 rounded-full flex-shrink-0" style={{ backgroundColor: d.color || "#9ca3af" }} />
                      {d.name}
                    </button>
                  );
                })}
              </div>
            )}
          </div>

          {/* Flag personale extra */}
          <div className="mt-4 flex items-start gap-3 bg-amber-50 border border-amber-200 rounded-lg px-4 py-3">
            <input type="checkbox" id="is_extra" checked={form.is_extra}
              onChange={function(e) { handleChange("is_extra", e.target.checked); }}
              className="w-4 h-4 accent-amber-600 mt-0.5" />
            <label htmlFor="is_extra" className="text-sm">
              <span className="font-medium text-amber-800 flex items-center gap-1">
                <UserCheck size={14} />
                Personale extra / avventizio
              </span>
              <span className="text-amber-700 text-xs">
                Attivalo per chi viene chiamato occasionalmente. Resta comunque in archivio per tenerne lo storico.
              </span>
            </label>
          </div>
        </div>

        {/* Contratto */}
        <div className="bg-white rounded-xl border border-gray-200 p-6">
          <div className="flex items-center gap-2 mb-4">
            <Calendar size={18} className="text-wine-600" />
            <h2 className="font-semibold text-gray-800">Contratto</h2>
          </div>
          {contrattoBloccato && (
            <p className="text-sm text-gray-500 mb-3">
              Questa scheda ha lo storico dei contratti: tipo, ore e date li cambia il super admin.
            </p>
          )}
          <fieldset disabled={contrattoBloccato} className={contrattoBloccato ? "opacity-60" : ""}>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Tipo contratto</label>
              <select value={form.contract_type}
                onChange={function(e) { handleChange("contract_type", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300">
                <option value="">— Seleziona —</option>
                {contractTypes.map(function(c) {
                  return <option key={c.id} value={c.value}>{c.label}</option>;
                })}
              </select>
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Ore settimanali</label>
              <input type="number" value={form.weekly_hours}
                onChange={function(e) { handleChange("weekly_hours", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                min={1} max={48} />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Data assunzione</label>
              <input type="date" value={form.hire_date}
                onChange={function(e) { handleChange("hire_date", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300" />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">
                Scadenza contratto <span className="text-gray-400 font-normal">(se applicabile)</span>
              </label>
              <input type="date" value={form.contract_end_date}
                onChange={function(e) { handleChange("contract_end_date", e.target.value); }}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300" />
            </div>
          </div>
          </fieldset>

          {/* Cosa succede allo storico dei contratti (migrazione 79): solo super admin */}
          {piano && (
            <div className="mt-4 p-4 bg-purple-50 border border-purple-200 rounded-lg space-y-3">
              <p className="text-sm font-medium text-purple-900">
                {piano.tipo === "nuovo" && "Storico dei contratti: salvando si registra il primo contratto, dal " + formatIsoToIt(form.hire_date) + (form.contract_end_date ? " al " + formatIsoToIt(form.contract_end_date) : " senza fine") + "."}
                {piano.tipo === "stesso" && "Questa UniLav è dello stesso contratto dal " + formatIsoToIt(piano.ultimo.inizio) + ": salvando si aggiornano fine, tipo e ore."}
                {piano.tipo === "proroga" && "Proroga: il contratto dal " + formatIsoToIt(piano.ultimo.inizio) + " si allunga " + (form.contract_end_date ? "fino al " + formatIsoToIt(form.contract_end_date) : "senza fine") + ". La scheda tiene l'inizio del contratto."}
                {piano.tipo === "trasformazione" && "Trasformazione: il contratto dal " + formatIsoToIt(piano.ultimo.inizio) + " finisce il " + formatIsoToIt(giornoPrima(form.hire_date)) + "; dal " + formatIsoToIt(form.hire_date) + " comincia il contratto nuovo" + (form.contract_end_date ? " fino al " + formatIsoToIt(form.contract_end_date) : ", senza fine") + "."}
                {piano.tipo === "rinnovo" && "Rinnovo: si aggiunge il contratto dal " + formatIsoToIt(form.hire_date) + (form.contract_end_date ? " al " + formatIsoToIt(form.contract_end_date) : " senza fine") + ". Il contratto precedente (" + formatIsoToIt(piano.ultimo.inizio) + " – " + formatIsoToIt(piano.ultimo.fine) + ") resta nello storico."}
                {piano.tipo === "vecchia" && "Questa UniLav comincia prima dell'ultimo contratto registrato (dal " + formatIsoToIt(piano.ultimo.inizio) + "): lo storico dei contratti non cambia. Controlla le date prima di salvare."}
                {piano.tipo === "allinea" && "Hai cambiato tipo, ore o date: salvando si corregge anche l'ultimo contratto dello storico (dal " + formatIsoToIt(piano.ultimo.inizio) + ")."}
              </p>

              {(piano.tipo === "rinnovo" || piano.tipo === "trasformazione") && contratti && contratti.length > 0 && (
                <div className="text-xs text-gray-600">
                  <p className="font-semibold text-gray-700 mb-1">Contratti già registrati</p>
                  {contratti.map(function(c) {
                    return (
                      <p key={c.id}>
                        {c.inizio ? formatIsoToIt(c.inizio) : "inizio mancante"} – {c.fine ? formatIsoToIt(c.fine) : "senza fine"}
                        {c.tipo ? " · " + c.tipo : ""}{c.ore ? " · " + c.ore + " ore" : ""}{c.qualifica ? " · " + c.qualifica : ""}
                      </p>
                    );
                  })}
                </div>
              )}

              {(piano.tipo === "rinnovo" || piano.tipo === "trasformazione") && paga && (
                <div>
                  <p className="text-sm text-gray-800">
                    {paga.tipo === null && "Nessun profilo paghe: la paga si imposta in Stipendi."}
                    {paga.tipo && paga.valore === null && "Nessuna paga registrata negli Stipendi."}
                    {paga.tipo === "resort" && paga.valore !== null && "Paga in vigore: " + numeroIt(paga.valore, 2) + " € al mese, dal " + formatIsoToIt(paga.dal) + "."}
                    {paga.tipo === "campagna" && paga.valore !== null && "Tariffa in vigore: " + numeroIt(paga.valore, 2) + " € all'ora, dal " + formatIsoToIt(paga.dal) + "."}
                  </p>
                  {paga.tipo && (
                    <div className="flex flex-wrap gap-2 mt-2 items-center">
                      <button type="button" onClick={function() { setPagaScelta("replico"); }}
                        className={pagaScelta === "replico" ? "px-3 py-1.5 rounded-lg text-sm bg-purple-700 text-white" : "px-3 py-1.5 rounded-lg text-sm border border-purple-300 text-purple-700"}>
                        Replico le condizioni
                      </button>
                      <button type="button" onClick={function() { setPagaScelta("nuova"); }}
                        className={pagaScelta === "nuova" ? "px-3 py-1.5 rounded-lg text-sm bg-purple-700 text-white" : "px-3 py-1.5 rounded-lg text-sm border border-purple-300 text-purple-700"}>
                        {paga.tipo === "resort" ? "Paga nuova" : "Tariffa nuova"}
                      </button>
                      {pagaScelta === "nuova" && (
                        <input type="text" inputMode="decimal" value={pagaNuova}
                          onChange={function(e) { setPagaNuova(e.target.value); }}
                          placeholder={paga.tipo === "resort" ? "€ al mese" : "€ all'ora"}
                          className="w-32 border border-purple-300 rounded-lg px-3 py-1.5 text-sm" />
                      )}
                    </div>
                  )}
                  {paga.tipo && (
                    <p className="text-xs text-gray-500 mt-1">
                      {pagaScelta === "replico"
                        ? "La paga in vigore resta valida anche per il contratto nuovo: negli Stipendi non si scrive niente."
                        : "La paga nuova entra negli Stipendi dal " + formatIsoToIt(pagaValidaDal(form.hire_date, paga.dal)) + "."}
                    </p>
                  )}
                </div>
              )}

              {piano.tipo === "rinnovo" && (
                <div>
                  <p className="text-sm text-gray-800">
                    {ferieResidue
                      ? "Risultano " + numeroIt(ferieResidue.residuo, 1) + " giorni di ferie da godere nel " + ferieResidue.anno + "."
                      : "Le ferie da godere non risultano (nessun dato)."}
                    {" Quanti giorni riporti nel contratto nuovo? (Se sono stati goduti o liquidati: 0.)"}
                  </p>
                  <input type="text" inputMode="decimal" value={ferieRiporto}
                    onChange={function(e) { setFerieRiporto(e.target.value); }}
                    placeholder="giorni"
                    className={"mt-2 w-32 border rounded-lg px-3 py-1.5 text-sm " + (String(ferieRiporto).trim() === "" ? "border-red-300" : "border-purple-300")} />
                </div>
              )}
            </div>
          )}
        </div>

        {/* Disponibilita — solo in modifica */}
        {isEdit && (
          <div className="bg-white rounded-xl border border-gray-200 p-6">
            <div className="flex items-center gap-2 mb-4">
              <Calendar size={18} className="text-wine-600" />
              <h2 className="font-semibold text-gray-800">Disponibilita settimanale</h2>
            </div>
            {availability.length === 0 ? (
              <p className="text-sm text-gray-400 mb-4">Nessuna disponibilita impostata</p>
            ) : (
              <div className="space-y-2 mb-4">
                {availability.map(function(a) {
                  return (
                    <div key={a.id} className="flex items-center justify-between bg-gray-50 rounded-lg px-3 py-2">
                      <span className="text-sm text-gray-700">
                        <span className="font-medium">{DAY_NAMES[a.day_of_week]}</span>
                        <span className="text-gray-400 mx-2">—</span>
                        {getMealLabel(a.meal_type)}
                      </span>
                      <button onClick={function() { removeAvailability(a.id); }}
                        className="p-1 hover:bg-red-100 rounded text-gray-400 hover:text-red-600 transition-colors">
                        <Trash2 size={14} />
                      </button>
                    </div>
                  );
                })}
              </div>
            )}
            <div className="flex gap-2 flex-wrap">
              <select value={newDay} onChange={function(e) { setNewDay(e.target.value); }}
                className="border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300">
                {DAY_NAMES.map(function(name, idx) {
                  return <option key={idx} value={idx.toString()}>{name}</option>;
                })}
              </select>
              <select value={newMeal} onChange={function(e) { setNewMeal(e.target.value); }}
                className="border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300">
                {mealTypes.length === 0 && <option value="">Nessun turno configurato</option>}
                {mealTypes.map(function(m) {
                  return <option key={m.id} value={m.value}>{m.label}</option>;
                })}
              </select>
              <button onClick={addAvailability}
                className="flex items-center gap-1 bg-wine-100 text-wine-700 px-3 py-2 rounded-lg text-sm hover:bg-wine-200 transition-colors">
                <Plus size={15} />
                Aggiungi
              </button>
            </div>
            {mealTypes.length === 0 && (
              <p className="text-xs text-amber-600 mt-2">Nessun turno configurato. Aggiungili in Impostazioni prima di procedere.</p>
            )}
          </div>
        )}

        {/* Note e Stato */}
        <div className="bg-white rounded-xl border border-gray-200 p-6">
          <div className="flex items-center gap-2 mb-4">
            <MapPin size={18} className="text-wine-600" />
            <h2 className="font-semibold text-gray-800">Note e Stato</h2>
          </div>
          <div className="space-y-4">
            <div>
              <label className="block text-sm font-medium text-gray-700 mb-1">Note interne</label>
              <textarea value={form.notes}
                onChange={function(e) { handleChange("notes", e.target.value); }}
                rows={3}
                className="w-full border border-gray-200 rounded-lg px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-wine-300"
                placeholder="Note interne sul dipendente..." />
            </div>
            {/* La vecchia spunta "Dipendente attivo" e' stata tolta il 30/10/2026:
                archiviare e riattivare si fa dai pulsanti della scheda, che
                prima controllano contratto in corso e turni futuri. Il valore
                di is_active viaggia comunque nel salvataggio, invariato. */}
            {isEdit && (
              <p className="text-sm text-gray-500">
                {form.is_active ? "Dipendente attivo." : "Dipendente non attivo."} Per archiviarlo, riattivarlo
                o eliminarlo usa i pulsanti in fondo alla sua scheda.
              </p>
            )}
          </div>
        </div>

        {/* Nomi simili trovati al salvataggio (30/10/2026) */}
        {similiSalvataggio && (
          <div className="bg-amber-50 border border-amber-300 rounded-xl p-4">
            <div className="flex items-start gap-2">
              <AlertTriangle size={18} className="text-amber-600 mt-0.5 flex-shrink-0" />
              <div className="flex-1 min-w-0">
                <p className="text-sm font-medium text-amber-800">Forse e&rsquo; gia&rsquo; in anagrafica</p>
                <p className="text-sm text-amber-700 mt-1">
                  Questi nomi somigliano a quello che stai inserendo. Se e&rsquo; la stessa persona, apri
                  la sua scheda (se e&rsquo; archiviata potrai riattivarla) invece di crearne una nuova.
                </p>
                <div className="mt-2">
                  {similiSalvataggio.map(function(x) { return rigaPersona(x, false); })}
                </div>
                <div className="flex gap-2 mt-3 flex-wrap">
                  <button
                    onClick={salvaComunque}
                    className="bg-amber-600 text-white px-3 py-1.5 rounded-lg text-sm hover:bg-amber-700 transition-colors">
                    E&rsquo; un&rsquo;altra persona: crea comunque
                  </button>
                  <button
                    onClick={function() { setSimiliSalvataggio(null); }}
                    className="border border-amber-300 text-amber-700 px-3 py-1.5 rounded-lg text-sm hover:bg-amber-100 transition-colors">
                    Annulla
                  </button>
                </div>
              </div>
            </div>
          </div>
        )}

        {/* Bottoni */}
        <div className="flex gap-3 pb-8">
          <button onClick={function() { navigate(isEdit ? "/staff/" + params.id : "/staff"); }}
            className="flex-1 border border-gray-200 text-gray-600 py-3 rounded-xl hover:bg-gray-50 transition-colors font-medium">
            Annulla
          </button>
          <button onClick={handleSubmit} disabled={saving || (isEdit && !riservatiCaricati)}
            className="flex-1 flex items-center justify-center gap-2 bg-wine-700 text-white py-3 rounded-xl hover:bg-wine-800 transition-colors font-medium disabled:opacity-50">
            <Save size={18} />
            {saving ? "Salvataggio..." : (isEdit ? "Salva modifiche" : "Crea dipendente")}
          </button>
        </div>

      </div>
    </div>
  );
}
