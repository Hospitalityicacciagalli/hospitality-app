# -*- coding: utf-8 -*-
# Generatore del foglio di esecuzione della MIGRAZIONE 68 (25/11/2026).
import os, sys
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.lib import colors
from reportlab.lib.styles import ParagraphStyle
from reportlab.platypus import (SimpleDocTemplate, Paragraph, Spacer, Table,
                                TableStyle, KeepTogether)
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfbase.pdfmetrics import registerFontFamily

# ------------------------------------------------------------------
# MODELLO (non da eseguire così com'è per un lavoro nuovo: si copia e
# si cambiano i contenuti). Funziona su Windows (Arial, Consolas,
# Segoe UI Symbol per le caselle) e su Linux (DejaVu).
# Uso:  py <questo_file>.py ["percorso del PDF da creare"]
# ------------------------------------------------------------------
def _primo(*percorsi):
    for p in percorsi:
        if os.path.exists(p):
            return p
    raise SystemExit('Font non trovato: ' + ', '.join(percorsi))

_W = 'C:/Windows/Fonts/'
_D = '/usr/share/fonts/truetype/dejavu/'
pdfmetrics.registerFont(TTFont('S', _primo(_W + 'arial.ttf', _D + 'DejaVuSans.ttf')))
pdfmetrics.registerFont(TTFont('SB', _primo(_W + 'arialbd.ttf', _D + 'DejaVuSans-Bold.ttf')))
pdfmetrics.registerFont(TTFont('M', _primo(_W + 'consola.ttf', _D + 'DejaVuSansMono.ttf')))
pdfmetrics.registerFont(TTFont('SYM', _primo(_W + 'seguisym.ttf', _D + 'DejaVuSans.ttf')))
registerFontFamily('S', normal='S', bold='SB', italic='S', boldItalic='SB')

t1 = ParagraphStyle('t1', fontName='SB', fontSize=15, leading=19)
t2 = ParagraphStyle('t2', fontName='SB', fontSize=11.5, leading=15, spaceBefore=8, spaceAfter=3)
n = ParagraphStyle('n', fontName='S', fontSize=9, leading=12)
ph = ParagraphStyle('ph', fontName='SB', fontSize=10, leading=13)
pc = ParagraphStyle('pc', fontName='S', fontSize=8.6, leading=11.2)
st = ParagraphStyle('st', parent=pc, textColor=colors.HexColor('#b00020'))

def C(s):
    return '<font name="M" size="8">' + s + '</font>'

CB = '<font name="SYM" size="15">\u2610</font>'
BOX = '<font name="SYM">\u2610</font>'

passi = []
def P(num, titolo, copia, atteso, ferma=None, csv=None, nota=None):
    passi.append((num, titolo, copia, atteso, ferma, csv, nota))

OK = '«Success. No rows returned».'
DESTR = ' Se compare l\'avviso «destructive operations» è atteso: premi <b>Run</b> (o «Run this query»).'

# ----------------------------------------------------------------- passi
P('0', 'Sola lettura — chi punta a customers, adesso',
  'da ' + C('select c.conrelid::regclass::text as tabella,') + ' fino a ' + C('order by 1, 2;'),
  '10 righe: customer_allergens.customer_id · customers.merged_into · customers_fusioni.sopravvissuto_id · '
  'customers_non_fusioni.a_id · customers_non_fusioni.b_id · eventi.cliente_id · gdpr_consents.customer_id · '
  'hic_clienti_legame.customer_id · prenotazione_clienti.cliente_id · reservations.customer_id.',
  ferma='le righe non sono queste dieci (una in più, una in meno, un nome diverso).',
  csv='Fusione_68_P0.csv')
P('0-bis', 'Sola lettura — prenotazioni senza la riga dell\'intestatario',
  'da ' + C('select') + ' (la riga subito sotto il riquadro «PASSO 0-BIS») fino a ' + C('pc.cliente_id = r.customer_id);'),
  'due colonne: <b>senza_nessuna_riga = 8</b> (anche 9 o 10 va bene) · <b>con_altre_righe = 0</b>. '
  'Scrivi qui il primo numero: ______',
  ferma='«con_altre_righe» non è 0.',
  csv='Fusione_68_P0bis.csv')
P('1', 'Verbale: tipo, fotografia dopo, annullamento',
  'da ' + C('alter table public.customers_fusioni') + ' fino a ' + C('add column if not exists annullata_da_nome text;'), OK)
P('2', 'Verbale: i due tipi ammessi',
  'da ' + C('do $$') + ' fino a ' + C('end $$;') + ' (quello sotto «PASSO 2»)', OK)
P('3', 'Legami del verbale: azione e riga di prima',
  'da ' + C('alter table public.customers_fusioni_legami') + ' fino a ' + C('add column if not exists riga_prima jsonb;'), OK)
P('4', 'Legami del verbale: le quattro azioni ammesse',
  'da ' + C('do $$') + ' fino a ' + C('end $$;') + ' (quello sotto «PASSO 4»)', OK)
P('5', 'Tabella nuova delle eliminazioni (chi e quando)',
  'da ' + C('create table if not exists public.clienti_eliminazioni (') + ' fino a ' + C(');'), OK)
P('6', 'Tabella eliminazioni: regole di accesso accese',
  'la riga ' + C('alter table public.clienti_eliminazioni enable row level security;'), OK)
P('7', 'Verbale in sola lettura (regole di accesso)',
  'da ' + C('do $$') + ' fino a ' + C('end $$;') + ' (quello sotto «PASSO 7»)',
  OK + DESTR + ' Possono comparire avvisi «… does not exist, skipping»: sono normali.')
P('8', 'Verbale: tolti i diritti di scrittura',
  'da ' + C('revoke insert, update, delete, truncate on table') + ' fino a ' + C('from anon, authenticated;'), OK)
P('9', 'Verbale: lettura per chi ha il login',
  'da ' + C('grant select on table') + ' fino a ' + C('to authenticated;'), OK)
P('10', 'Niente più cancellazione diretta delle schede cliente',
  'la riga ' + C('revoke delete, truncate on table public.customers from anon, authenticated;'), OK + DESTR)
P('11', 'daily_reservations chiusa in scrittura',
  'la riga ' + C('revoke insert, update, delete, truncate on table public.daily_reservations …'), OK + DESTR)
P('12', 'Funzione: il nome di chi firma',
  'da ' + C('create or replace function public.clienti_nome_utente(p_user_id uuid)') + ' fino a ' + C('$fn$;'), OK)
P('13', 'Funzione interna: chiusa a tutti',
  'la riga ' + C('revoke execute on function public.clienti_nome_utente(uuid) …'), OK)
P('14', 'Funzione: firma col PIN obbligatoria + permesso Clienti',
  'da ' + C('create or replace function public.clienti_firma_modifica(p_gettone uuid)') + ' fino a ' + C('$fn$;'), OK)
P('15', 'Funzione interna: chiusa a tutti',
  'la riga ' + C('revoke execute on function public.clienti_firma_modifica(uuid) …'), OK)
P('16', 'Funzione: chi usa una scheda',
  'da ' + C('create or replace function public.cliente_usi(p_cliente uuid)') + ' fino a ' + C('$fn$;'), OK)
P('17', 'cliente_usi: tolta a chi non ha il login',
  'la riga ' + C('revoke execute on function public.cliente_usi(uuid) from public, anon;'), OK)
P('18', 'cliente_usi: data a chi ha il login',
  'la riga ' + C('grant execute on function public.cliente_usi(uuid) to authenticated;'), OK)
P('19', 'Funzione FONDI (la più lunga: circa 390 righe)',
  'da ' + C('create or replace function public.clienti_fondi(') + ' fino a ' + C('$fn$;') +
  ' — controlla che la fine copiata sia ' + C('return v_fusione; end; $fn$;'),
  OK + DESTR)
P('20', 'clienti_fondi: tolta a chi non ha il login',
  'la riga ' + C('revoke execute on function public.clienti_fondi(…) from public, anon;'), OK)
P('21', 'clienti_fondi: data a chi ha il login',
  'la riga ' + C('grant execute on function public.clienti_fondi(…) to authenticated;'), OK)
P('22', 'Funzione ELIMINA',
  'da ' + C('create or replace function public.cliente_elimina(') + ' fino a ' + C('$fn$;'), OK + DESTR)
P('23', 'cliente_elimina: tolta a chi non ha il login',
  'la riga ' + C('revoke execute on function public.cliente_elimina(uuid, uuid, uuid) from public, anon;'), OK)
P('24', 'cliente_elimina: data a chi ha il login',
  'la riga ' + C('grant execute on function public.cliente_elimina(uuid, uuid, uuid) to authenticated;'), OK)
P('25', 'Funzione ANNULLA FUSIONE',
  'da ' + C('create or replace function public.fusione_annulla(') + ' fino a ' + C('$fn$;') +
  ' — la fine copiata dev\'essere ' + C('return jsonb_build_object(\'riportate\', … ); end; $fn$;'),
  OK + DESTR)
P('26', 'fusione_annulla: tolta a chi non ha il login',
  'la riga ' + C('revoke execute on function public.fusione_annulla(uuid, uuid) from public, anon;'), OK)
P('27', 'fusione_annulla: data a chi ha il login',
  'la riga ' + C('grant execute on function public.fusione_annulla(uuid, uuid) to authenticated;'), OK)
P('28', 'I pasti gift card ricevono la riga dell\'intestatario',
  'da ' + C('insert into public.prenotazione_clienti (prenotazione_id, cliente_id, ordine, creata_da_nome)') +
  ' fino a ' + C('… where pc.prenotazione_id = r.id);'),
  OK + ' Quante righe ha scritto lo dice la verifica V3.')
P('29', 'Avviso al sistema: ricarica l\'elenco delle funzioni',
  'la riga ' + C('notify pgrst, \'reload schema\';'), OK)

verifiche = [
  ('V1', 'Le funzioni nuove e chi può chiamarle',
   'da ' + C('select p.proname as funzione,') + ' fino a ' + C('order by 1;'),
   [['funzione', 'definer', 'authenticated', 'anon'],
    ['cliente_elimina', 'sì', 'sì', 'no'],
    ['cliente_usi', 'no', 'sì', 'no'],
    ['clienti_firma_modifica', 'sì', 'no', 'no'],
    ['clienti_fondi', 'sì', 'sì', 'no'],
    ['clienti_nome_utente', 'sì', 'no', 'no'],
    ['fusione_annulla', 'sì', 'sì', 'no']],
   'Fusione_V1.csv', None),
  ('V2', 'Verbale e schede dopo la chiusura',
   'da ' + C('select t.relname as tabella,') + ' fino a ' + C('order by 1;'),
   [['tabella', 'lettura', 'inserim.', 'modifica', 'cancell.', 'regole'],
    ['clienti_eliminazioni', 'sì', 'no', 'no', 'no', '…_lettura (SELECT)'],
    ['customers', 'sì', 'sì', 'sì', 'NO', '3 regole di prima'],
    ['customers_fusioni', 'sì', 'no', 'no', 'no', '…_lettura (SELECT)'],
    ['customers_fusioni_legami', 'sì', 'no', 'no', 'no', '…_lettura (SELECT)'],
    ['customers_fusioni_schede', 'sì', 'no', 'no', 'no', '…_lettura (SELECT)'],
    ['customers_non_fusioni', 'sì', 'no', 'no', 'no', '…_lettura (SELECT)'],
    ['daily_reservations', 'sì', 'no', 'no', 'no', '(vuoto)']],
   'Fusione_V2.csv', None),
  ('V3', 'Prenotazioni ancora senza la riga dell\'intestatario',
   'da ' + C('select') + ' (sotto il riquadro «V3») fino a ' + C('as righe_scritte_dalla_68;'),
   [['senza_nessuna_riga', 'con_altre_righe', 'righe_scritte_dalla_68'],
    ['0', '0', 'il numero del passo 0-bis']],
   'Fusione_V3.csv', None),
  ('V4', 'Chi usa le due schede DE CRESCENZO',
   'da ' + C('select left(c.id::text, 8) as scheda,') + ' fino a ' + C('order by 1, 4;'),
   [['scheda', 'tabella', 'righe', 'conta_come_uso'],
    ['2cb50633', 'gdpr_consents', '1', 'false'],
    ['2cb50633', 'prenotazione_clienti', '2', 'true'],
    ['2cb50633', 'reservations', '2', 'true'],
    ['b44ea4d5', 'gdpr_consents', '1', 'false'],
    ['b44ea4d5', 'hic_clienti_legame', '1', 'true'],
    ['b44ea4d5', 'prenotazione_clienti', '1', 'true']],
   'Fusione_V4.csv', 'Se nel frattempo DE CRESCENZO ha avuto un\'altra prenotazione, un numero può essere più alto: va bene, annotalo.'),
  ('V5', 'Spunte dei consensi diverse dalla riga registrata (solo informativa)',
   'da ' + C('select t.tipo,') + ' fino a ' + C('order by t.tipo;'),
   [['tipo', 'spunta_si_nessuna_riga', 'spunta_diversa_dalla_riga'],
    ['data_processing', 'da 0 a 30', 'da 0 a 30'],
    ['health_data', 'da 0 a 30', 'da 0 a 30'],
    ['marketing', 'da 0 a 30', 'da 0 a 30']],
   'Fusione_V5.csv', 'Nessun numero qui ferma il lavoro: serve a sapere quanto contano le spunte vecchie.'),
]

# ----------------------------------------------------------------- pagina

def blocco_passo(p):
    num, titolo, copia, atteso, ferma, csv, nota = p
    righe = [
        [Paragraph(CB, n), Paragraph('PASSO ' + num + ' — ' + titolo, ph)],
        ['', Paragraph('<b>Copia:</b> ' + copia, pc)],
        ['', Paragraph('<b>Deve succedere:</b> ' + atteso, pc)],
    ]
    if csv:
        righe.append(['', Paragraph('<b>Salva il risultato come</b> ' + C(csv) + ' in «Claude outputs».', pc)])
    if ferma:
        righe.append(['', Paragraph('<b>STOP — FERMATI e scrivimi se</b> ' + ferma, st)])
    if nota:
        righe.append(['', Paragraph(nota, pc)])
    righe.append(['', Paragraph('<b>Esito:</b>  ' + BOX + ' come previsto   ' + BOX + ' diverso → ________________________________________', pc)])
    t = Table(righe, colWidths=[9 * mm, 168 * mm])
    t.setStyle(TableStyle([
        ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ('BOX', (0, 0), (-1, -1), 0.6, colors.HexColor('#9aa3ad')),
        ('BACKGROUND', (0, 0), (-1, 0), colors.HexColor('#eef2f6')),
        ('TOPPADDING', (0, 0), (-1, -1), 2.5),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 2.5),
        ('LEFTPADDING', (0, 0), (-1, -1), 4),
    ]))
    return KeepTogether([t, Spacer(1, 4)])

def blocco_verifica(v):
    num, titolo, copia, tabella, csv, nota = v
    dati = [[Paragraph(str(c), pc) for c in r] for r in tabella]
    nc = len(tabella[0])
    prima = 52 * mm if nc > 3 else 60 * mm
    tt = Table(dati, hAlign='LEFT', colWidths=[prima] + [(160 * mm - prima) / (nc - 1)] * (nc - 1))
    tt.setStyle(TableStyle([
        ('GRID', (0, 0), (-1, -1), 0.4, colors.HexColor('#c4cbd3')),
        ('BACKGROUND', (0, 0), (-1, 0), colors.HexColor('#f4f6f8')),
        ('TOPPADDING', (0, 0), (-1, -1), 1.2), ('BOTTOMPADDING', (0, 0), (-1, -1), 1.2),
    ]))
    righe = [
        [Paragraph(CB, n), Paragraph(num + ' — ' + titolo, ph)],
        ['', Paragraph('<b>Copia:</b> ' + copia, pc)],
        ['', Paragraph('<b>Deve uscire:</b>', pc)],
        ['', tt],
        ['', Paragraph('<b>Salva il risultato come</b> ' + C(csv) + ' in «Claude outputs».', pc)],
    ]
    if nota:
        righe.append(['', Paragraph(nota, pc)])
    righe.append(['', Paragraph('<b>Esito:</b>  ' + BOX + ' come previsto   ' + BOX + ' diverso → ________________________________________', pc)])
    t = Table(righe, colWidths=[9 * mm, 168 * mm])
    t.setStyle(TableStyle([
        ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ('BOX', (0, 0), (-1, -1), 0.6, colors.HexColor('#9aa3ad')),
        ('BACKGROUND', (0, 0), (-1, 0), colors.HexColor('#eef2f6')),
        ('TOPPADDING', (0, 0), (-1, -1), 2.5), ('BOTTOMPADDING', (0, 0), (-1, -1), 2.5),
        ('LEFTPADDING', (0, 0), (-1, -1), 4),
    ]))
    return KeepTogether([t, Spacer(1, 4)])

def piede(canvas, doc):
    canvas.saveState()
    canvas.setFont('S', 7.5)
    canvas.setFillColor(colors.HexColor('#6b7480'))
    canvas.drawString(16 * mm, 9 * mm, 'Hospitality 2026 · Esecuzione migrazione 68 — fusione ed eliminazione dei clienti')
    canvas.drawRightString(194 * mm, 9 * mm, 'pagina %d' % doc.page)
    canvas.restoreState()

USCITA = sys.argv[1] if len(sys.argv) > 1 else 'Claude outputs/Esecuzione_Migrazione_68.pdf'
doc = SimpleDocTemplate(USCITA, pagesize=A4,
                        leftMargin=16 * mm, rightMargin=16 * mm, topMargin=14 * mm, bottomMargin=15 * mm,
                        title='Esecuzione migrazione 68', author='Hospitality 2026')
s = []
s.append(Paragraph('Esecuzione della migrazione 68 — fusione ed eliminazione dei clienti', t1))
s.append(Spacer(1, 3))
s.append(Paragraph('Data: ____________   Ora inizio: ________   Ora fine: ________   Eseguita da: ______________________', n))
s.append(Spacer(1, 6))
s.append(Paragraph('Prima di cominciare', t2))
prel = [
    'Il file è <b>' + C('C:\\Progetti\\hospitality-app\\supabase\\migrazioni\\68_clienti_fusione_eliminazione.sql') +
    '</b> e la prima riga di testo dice «MIGRAZIONE 68 — FUSIONE ED ELIMINAZIONE DEI CLIENTI».',
    'Supabase aperto sul progetto giusto, <b>SQL Editor</b>, pagina ricaricata (F5).',
    'Nessuno sta usando la scheda Clienti in questo momento (meglio a servizio chiuso).',
]
for x in prel:
    s.append(Table([[Paragraph(CB, n), Paragraph(x, n)]], colWidths=[9 * mm, 168 * mm],
                   style=[('VALIGN', (0, 0), (-1, -1), 'MIDDLE')]))
s.append(Spacer(1, 5))
s.append(Paragraph('<b>Come si fa ogni passo:</b> «New query» → incolla <b>solo</b> quel passo → <b>Run</b> → guarda il risultato → spunta. '
                   'Ogni passo si può ripetere senza danni. Se un passo dà un errore: <b>fermati</b>, fotografa o copia il messaggio e scrivimelo. '
                   'Non si committa niente: la migrazione si committa insieme alle pagine.', n))

s.append(Paragraph('Le due letture di controllo (non cambiano niente)', t2))
for p in passi[:2]:
    s.append(blocco_passo(p))
s.append(KeepTogether([Paragraph('La migrazione (passi 1–29)', t2), blocco_passo(passi[2])]))
for p in passi[3:]:
    s.append(blocco_passo(p))
s.append(KeepTogether([Paragraph('Le verifiche (non cambiano niente)', t2), blocco_verifica(verifiche[0])]))
for v in verifiche[1:]:
    s.append(blocco_verifica(v))
s.append(Paragraph('Alla fine', t2))
for x in ['Nella cartella «Claude outputs» ci sono 7 file: Fusione_68_P0.csv, Fusione_68_P0bis.csv, Fusione_V1…V5.csv.',
          'Scrivi a Claude: «68 eseguita» (più gli esiti «diverso», se ce ne sono).',
          'NON usare «Azzera importati» finché non arrivano le pagine nuove.']:
    s.append(Table([[Paragraph(CB, n), Paragraph(x, n)]], colWidths=[9 * mm, 168 * mm],
                   style=[('VALIGN', (0, 0), (-1, -1), 'MIDDLE')]))
doc.build(s, onFirstPage=piede, onLaterPages=piede)
print('scritto: ' + USCITA)
