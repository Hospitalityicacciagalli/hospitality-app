# -*- coding: utf-8 -*-
# Generatore del verbale di prova «fusione ed eliminazione dei clienti» (25/11/2026).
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



def blocco(num, titolo, fai, atteso, ferma=None):
    righe = [
        [Paragraph(CB, n), Paragraph(num + ' — ' + titolo, ph)],
        ['', Paragraph('<b>Fai:</b> ' + fai, pc)],
        ['', Paragraph('<b>Deve succedere:</b> ' + atteso, pc)],
    ]
    if ferma:
        righe.append(['', Paragraph('<b>STOP — fermati e scrivimi se</b> ' + ferma, st)])
    righe.append(['', Paragraph('<b>Esito:</b>  ' + BOX + ' OK   ' + BOX + ' diverso → ________________________________________________', pc)])
    t = Table(righe, colWidths=[9 * mm, 168 * mm])
    t.setStyle(TableStyle([
        ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ('BOX', (0, 0), (-1, -1), 0.6, colors.HexColor('#9aa3ad')),
        ('BACKGROUND', (0, 0), (-1, 0), colors.HexColor('#eef2f6')),
        ('TOPPADDING', (0, 0), (-1, -1), 2.5), ('BOTTOMPADDING', (0, 0), (-1, -1), 2.5),
        ('LEFTPADDING', (0, 0), (-1, -1), 4),
    ]))
    return [t, Spacer(1, 4)]

def sezione(titolo, blocchi):
    out = [KeepTogether([Paragraph(titolo, t2)] + blocchi[0])]
    for b in blocchi[1:]:
        out.append(KeepTogether(b))
    return out

def riga_semplice(x):
    return Table([[Paragraph(CB, n), Paragraph(x, n)]], colWidths=[9 * mm, 168 * mm],
                 style=[('VALIGN', (0, 0), (-1, -1), 'MIDDLE')])

FILES = ('supabase/migrazioni/68_clienti_fusione_eliminazione.sql · src/components/FusioneClienti.jsx · '
         'src/lib/caricaABlocchi.js · src/pages/CustomerDetail.jsx · src/pages/CustomerList.jsx · '
         'src/pages/ReservationForm.jsx · src/pages/GiftCardPage.jsx · src/pages/ImportPrenotazioniPage.jsx')

S = []
S += sezione('0. Commit e versione', [
    blocco('0.1', 'Commit (GitHub Desktop)',
           'in «Changes» spunta <b>solo questi 8 file</b> (mai la cartella «Claude outputs»): ' + C(FILES) +
           '. Messaggio: ' + C('Fusione ed eliminazione dei clienti (migrazione 68)') + '. «Commit to main», poi «Push origin».',
           'Vercel costruisce la versione nuova in qualche minuto. Annota la sigla del commit (History, prime 7 cifre): ________'),
    blocco('0.2', 'Versione sul dispositivo della prova',
           'apri l\'app; guarda la riga «Versione xxxxxxx · data» in fondo al menu. Se compare la striscia blu «Aggiorna ora», premila.',
           'la sigla è quella del punto 0.1.', 'dopo 10 minuti la sigla è ancora quella vecchia.'),
])

S += sezione('A. Elenco clienti', [
    blocco('A1', 'Elenco completo',
           'Clienti. Leggi il numero in alto e scorri fino in fondo.',
           '«N clienti registrati» con N intorno a 860; in fondo ci sono i cognomi che cominciano per Z (o le ultime lettere).'),
    blocco('A2', 'Mostra anche le disattivate',
           'spunta «Mostra anche le disattivate».',
           'in alto «· 9 disattivati» (o il numero di oggi); quelle schede compaiono in grigio con l\'etichetta «Disattivata». '
           'Togli la spunta: spariscono di nuovo.'),
])

S += sezione('B. Disattiva, riattiva, elimina davvero (scheda di prova)', [
    blocco('B1', 'Scheda di prova',
           '«Nuovo Cliente»: nome ' + C('Prova') + ', cognome ' + C('Eliminazione') + ', nessun telefono. Salva.',
           'la scheda si apre; in alto ci sono «Unisci» e «Modifica»; in fondo la «Zona Pericolosa» con «Disattiva Cliente» ed «Elimina scheda…».'),
    blocco('B2', 'Disattiva',
           '«Disattiva Cliente» → «Sì, disattiva».',
           'torni all\'elenco e «Eliminazione Prova» non c\'è. Con «Mostra anche le disattivate» c\'è, in grigio.'),
    blocco('B3', 'Riattiva',
           'apri la scheda grigia.',
           'striscia grigia «Scheda disattivata: non compare nelle ricerche» con «Riattiva»; il pulsante «Unisci» non c\'è. '
           'Premi «Riattiva»: messaggio verde «Scheda riattivata…», la striscia sparisce.'),
    blocco('B4', 'Elimina davvero (scheda mai usata)',
           '«Elimina scheda…».',
           'la finestra dice che la scheda <b>non è usata</b> e verrà cancellata per sempre. Il pulsante rosso è spento finché non spunti '
           '«Ho capito: non si può annullare». Spunta → «Elimina per sempre (firma col PIN)» → nome + PIN → torni all\'elenco; '
           'la scheda non c\'è più, nemmeno con «Mostra anche le disattivate».'),
])

S += sezione('C. DE CRESCENZO: la fusione', [
    blocco('C1', 'Prima della fusione',
           'cerca «crescenzo» in Clienti. Apri la scheda con il telefono «ame.deang79@gmail.com, 3402851844» (la chiamo <b>A</b>). '
           'Guarda lo Storico.',
           'nell\'elenco <b>due</b> «DE CRESCENZO STEFANO». Nello Storico di A: cena del 27/11 e cena del 28/11.'),
    blocco('C2', 'Apri «Unisci»',
           'nella scheda A premi «Unisci».',
           'finestra «Unisci schede della stessa persona»; fra i «Possibili doppioni» c\'è DE CRESCENZO STEFANO, «debole · Stesso nome e '
           'cognome», 3358010470. Premilo («Aggiungi»): compare fra le «Schede da unire».'),
    blocco('C3', 'Confronto',
           '«Confronta le 2 schede».',
           'due riquadri. A: «inserita a mano · …prenotazioni da intestatario: 2 · presenze nelle prenotazioni: 2 · consensi privacy: 1». '
           'L\'altra (<b>B</b>): «da Hotel in Cloud · …presenze nelle prenotazioni: 1 · collegamento a Hotel in Cloud: 1 · consensi privacy: 1».'),
    blocco('C4', 'Scegli la scheda che resta e i dati',
           'tocca il riquadro di <b>B</b> (da Hotel in Cloud) → «Resta questa». Guarda la riga «Telefono»: due scelte. '
           'Lascia scelto quello giusto (decidi tu: ______________________). Email: una sola, quella di B.',
           'B ha il segno di spunta; A dice «Diventa unita». Se un campo ha due valori diversi le scelte sono pulsanti, e per Note e '
           'Allergie c\'è anche «Unisci i testi».'),
    blocco('C5', 'Firma',
           '«Unisci in «DE CRESCENZO STEFANO» (firma col PIN)» → il tuo nome + PIN.',
           'sei nella scheda <b>B</b>, messaggio verde «Schede unite…». Nuovo riquadro «Schede unite in questa»: data di oggi, «Unita a '
           'questa: DE CRESCENZO STEFANO (inserita a mano) · firmata da …».',
           'compare un errore rosso (copialo qui sotto).'),
    blocco('C6', 'Storico e privacy dopo la fusione',
           'nella scheda B guarda Storico e Privacy.',
           'Storico: cena del 27/11 <b>una volta sola</b> e cena del 28/11. Privacy: «Trattamento dati personali» spuntato.'),
    blocco('C7', 'La giornata del 27/11',
           'Prenotazioni → 27/11 cena: apri la prenotazione DE CRESCENZO.',
           'un nome solo, DE CRESCENZO STEFANO (non più due); il numero degli ospiti è quello di prima (non cambia mai con la fusione).'),
    blocco('C8', 'Ricerche',
           'nuova prenotazione (senza salvare): cerca «crescenzo» nel cliente; poi apri la «lista clienti».',
           'un solo DE CRESCENZO STEFANO in tutti e due i posti. Esci senza salvare.'),
    blocco('C9', 'L\'indirizzo vecchio di A',
           'torna indietro col pulsante «indietro» del browser fino alla pagina della scheda A (o riapri l\'indirizzo che avevi).',
           'si apre la scheda <b>B</b> con la striscia ambra «La scheda «DE CRESCENZO STEFANO» è stata unita a questa…».'),
])

S += sezione('D. DE CRESCENZO: annulla e rifai', [
    blocco('D1', 'Annulla la fusione',
           'nella scheda B, riquadro «Schede unite in questa» → «Annulla la fusione» → «Sì, annulla (firma col PIN)» → nome + PIN.',
           'messaggio verde «Fatto: N righe riportate com\'erano» con N fra 5 e 8, <b>senza</b> «non si potevano riportare». '
           'Il riquadro dice «Annullata il … da …».',
           'compare «… non si potevano riportare …» (annota il numero).'),
    blocco('D2', 'Tutto come prima',
           'cerca di nuovo «crescenzo» in Clienti; apri A.',
           'due schede di nuovo; A ha il suo telefono e il suo Storico (27/11 e 28/11); B ha solo il 27/11. '
           'Nella giornata del 27/11 la prenotazione ha di nuovo due nomi.'),
    blocco('D3', 'Rifai la fusione (per tenerla)',
           'ripeti C2–C5 (resta B).',
           'come in C5. Da qui DE CRESCENZO è una scheda sola, quella legata a Hotel in Cloud.'),
])

S += sezione('E. Elimina spostando (schede di prova)', [
    blocco('E1', 'Due schede di prova e una prenotazione',
           'crea i clienti ' + C('Prova Spostamento') + ' e ' + C('Prova Destinazione') + '. Crea una prenotazione a nome di «Prova Spostamento» '
           'in una data lontana (es. un giorno di gennaio 2027), 2 ospiti.',
           'la prenotazione compare nello Storico di «Spostamento Prova».'),
    blocco('E2', 'Elimina: scheda usata',
           'scheda «Spostamento Prova» → «Elimina scheda…».',
           'la finestra dice che la scheda è usata («prenotazioni da intestatario: 1 · presenze nelle prenotazioni: 1») e chiede '
           'su quale scheda spostare. Allergeni e consensi «non passano».'),
    blocco('E3', 'Sposta ed elimina',
           'cerca «Prova Destinazione», sceglila → «Sposta ed elimina (firma col PIN)» → nome + PIN.',
           'sei nella scheda «Destinazione Prova», striscia ambra «La scheda «Spostamento Prova» è stata unita a questa»; nello Storico '
           'c\'è la prenotazione di gennaio; nel riquadro «Eliminata spostando qui i suoi dati: Spostamento Prova».'),
    blocco('E4', 'Annulla l\'eliminazione',
           '«Annulla l\'eliminazione» → «Sì, annulla» → PIN.',
           '«Fatto: 2 righe riportate com\'erano» (circa). «Spostamento Prova» torna nell\'elenco con la sua prenotazione.'),
    blocco('E5', 'Pulizia',
           'cancella la prenotazione di prova; poi su tutte e due le schede di prova «Elimina scheda…».',
           'la finestra dice che sono <b>usate</b> (compaiono in un verbale di fusione: è giusto, il verbale non si perde). '
           'Chiudi la finestra e usa «Disattiva Cliente» su tutte e due.'),
])

S += sezione('F. Permessi e pagine collegate', [
    blocco('F1', 'Chi ha Clienti solo in lettura',
           'con una postazione che ha Clienti = Lettura (es. cucina), apri una scheda cliente.',
           'nessun «Unisci», nessun «Modifica», nessuna «Zona Pericolosa»; niente «Nuovo Cliente» nell\'elenco.'),
    blocco('F2', 'Firma di chi non ha il permesso (facoltativo)',
           'da una postazione con Clienti = Scrittura apri «Elimina scheda…» su una scheda qualunque, scegli e firma col PIN di una persona '
           'che ha Clienti in sola lettura. Poi chiudi.',
           'messaggio rosso «Serve il permesso Clienti in modifica.»; niente è cambiato.'),
    blocco('F3', 'Importa prenotazioni',
           'apri Prenotazioni → Importa (se la vedi).',
           'in fondo, al posto di «Azzera dati importati», c\'è la frase grigia che dice che è stato tolto.'),
    blocco('F4', 'Gift card (per calendario)',
           'alla prossima volta che prenoti un pasto dalla pagina di una gift card: apri quella prenotazione nella giornata.',
           'il nome del beneficiario c\'è (come sempre). Non serve farlo apposta oggi.'),
])

S.append(Paragraph('Alla fine', t2))
for x in ['Scrivimi gli esiti «diverso» (anche solo il numero del passo).',
          'Decidi se tenere disattivate o cancellare a mano le prenotazioni e le schede di prova rimaste.']:
    S.append(riga_semplice(x))

def piede2(canvas, doc):
    canvas.saveState()
    canvas.setFont('S', 7.5)
    canvas.setFillColor(colors.HexColor('#6b7480'))
    canvas.drawString(16 * mm, 9 * mm, 'Hospitality 2026 · Verbale di prova — fusione ed eliminazione dei clienti (migrazione 68)')
    canvas.drawRightString(194 * mm, 9 * mm, 'pagina %d' % doc.page)
    canvas.restoreState()

USCITA = sys.argv[1] if len(sys.argv) > 1 else 'Claude outputs/Verbale_Fusione_Clienti.pdf'
doc = SimpleDocTemplate(USCITA, pagesize=A4,
                        leftMargin=16 * mm, rightMargin=16 * mm, topMargin=14 * mm, bottomMargin=15 * mm,
                        title='Verbale di prova — fusione ed eliminazione dei clienti', author='Hospitality 2026')
top = [Paragraph('Verbale di prova — fusione ed eliminazione dei clienti', t1), Spacer(1, 3),
       Paragraph('Data: ____________   Dispositivo: ________________   Sigla versione: ________   Provato da: ______________', n),
       Spacer(1, 4),
       Paragraph('Ogni firma col PIN la fa una persona con Clienti = Scrittura. Le parti B ed E usano schede di prova; la parte C/D usa '
                 'DE CRESCENZO STEFANO, che è un doppione vero (nato il 22/11 dal pulsante Camere). Se un passo va diverso, scrivilo '
                 'e vai avanti solo se non tocca i passi successivi.', n)]
doc.build(top + S, onFirstPage=piede2, onLaterPages=piede2)
print('scritto: ' + USCITA)
