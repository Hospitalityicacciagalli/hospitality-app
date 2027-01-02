// ============================================================
// CONTRATTI — IL CALCOLO UNICO «SOTTO CONTRATTO»
// ============================================================
//
// Nato il 18/12/2026 con la migrazione 79 (storico dei contratti).
// Una sola regola per Stipendi del mese, Giornate, Turni e Ferie
// (regola 31: un calcolo in due copie diverge).
//
// I periodi arrivano da staff_contratti_periodi: solo le date, letti
// anche da chi non e' super admin.
//
// Regole decise il 18/12:
// - scheda con righe di contratto: conta se una riga copre i giorni;
// - una riga senza fine conta solo se la scheda e' attiva (un archiviato
//   con il contratto aperto resta fuori);
// - scheda senza righe: valgono le date della scheda, come prima.
// ============================================================

import { supabase } from './supabase';

function giorno(v) {
  return v ? String(v).slice(0, 10) : null;
}

// Periodi dei contratti, per scheda: { staff_id: [{ inizio, fine }] }.
// ids = null legge tutte le schede. Se la lettura fallisce torna {}:
// le pagine ripiegano sulle date della scheda, come prima della 79.
// Con erroreBlocca = true invece la promessa fallisce: serve a chi, da
// questi periodi, scrive righe nel database (Stipendi -> Mese).
export function caricaPeriodi(ids, erroreBlocca) {
  return supabase
    .rpc('staff_contratti_periodi', { p_staff_ids: ids })
    .then(function (res) {
      var mappa = {};
      if (res.error) {
        console.error('staff_contratti_periodi:', res.error.message);
        if (erroreBlocca) throw new Error(res.error.message);
        return mappa;
      }
      (res.data || []).forEach(function (r) {
        if (!mappa[r.staff_id]) mappa[r.staff_id] = [];
        mappa[r.staff_id].push({ inizio: giorno(r.inizio), fine: giorno(r.fine) });
      });
      return mappa;
    });
}

// La scheda ha almeno una riga di contratto?
export function haContratti(staff, periodi) {
  if (!staff || !periodi) return false;
  var righe = periodi[staff.id];
  return !!(righe && righe.length);
}

// Un contratto copre almeno un giorno fra dal e al (date 'AAAA-MM-GG')?
export function copertoTra(staff, periodi, dal, al) {
  if (!staff) return false;

  if (!haContratti(staff, periodi)) {
    // Nessuna riga: le date della scheda (regola di prima della 79).
    var assunto = giorno(staff.hire_date);
    var cessato = giorno(staff.contract_end_date);
    if (assunto && assunto > al) return false;
    if (cessato && cessato < dal) return false;
    // Archiviato senza data di fine: non ha un contratto da cui dedurre i giorni.
    if (staff.is_active === false && !cessato) return false;
    return true;
  }

  var attiva = staff.is_active !== false;
  return periodi[staff.id].some(function (p) {
    if (!p.fine && !attiva) return false;
    if (p.inizio && p.inizio > al) return false;
    if (p.fine && p.fine < dal) return false;
    return true;
  });
}

// La cessazione registrata vale ancora? No se la persona e' stata riassunta:
// scheda attiva e contratto che comincia dopo la data di cessazione. La data
// resta sulla scheda come storia, ma non decide piu' niente.
export function cessazioneInVigore(staff) {
  if (!staff || !staff.data_cessazione) return false;
  var riassunto = staff.is_active !== false
    && !!staff.hire_date
    && giorno(staff.hire_date) > giorno(staff.data_cessazione);
  return !riassunto;
}

// Anno del primo contratto (per l'elenco degli anni Ferie).
// Senza righe con un inizio: l'anno di inizio della scheda; se manca, null.
export function primoAnnoContratto(staff, periodi) {
  if (!staff) return null;
  var primo = null;
  if (haContratti(staff, periodi)) {
    periodi[staff.id].forEach(function (p) {
      if (p.inizio && (!primo || p.inizio < primo)) primo = p.inizio;
    });
  }
  if (!primo) primo = giorno(staff.hire_date);
  return primo ? parseInt(primo.substring(0, 4), 10) : null;
}
