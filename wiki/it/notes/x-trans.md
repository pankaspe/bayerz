# Una demosaicizzazione per X-Trans

Come abbiamo scritto un nostro metodo per i sensori X-Trans di Fujifilm, e quanto funziona bene.
Dicembre 2026.

## Il problema

Quasi tutti i sensori ripetono un quadrato di 2 × 2 colori, il [filtro di
Bayer](../how-it-works/sensor-to-picture.md). X-Trans di Fujifilm ne ripete uno di 6 × 6. Più della
metà dei suoi fotositi è verde, e alcuni rossi e blu non hanno vicino nessun altro dello stesso
colore. Il metodo che Bayerz usa per i sensori Bayer qui non può funzionare, perché si aspetta di
trovare ogni colore a un passo di distanza.

La soluzione abituale è il metodo di Markesteijn. Ricostruisce l'immagine più volte, una per ogni
direzione che il dettaglio può seguire, e per ogni pixel sceglie quella che è venuta più uniforme.

## Cosa abbiamo provato

Abbiamo misurato tre metodi su fotografie di cui si conoscono i colori veri.

1. **Quello di Markesteijn**, in tre passaggi, come riferimento.
2. **Il colore dalle frequenze.** Su un mosaico regolare il colore occupa frequenze fisse, separate
   dalla luce, e da lì si può estrarre. È rimasto molto indietro, a circa 36 dB.
3. **Pesi imparati da fotografie.** Ogni colore mancante è una somma pesata dei fotositi intorno,
   con i pesi che danno l'errore più piccolo su immagini reali.

Il terzo ha dato i risultati migliori, quindi abbiamo costruito quello.

## Come funziona

1. Un primo filtro stima quanta luce c'è intorno a ogni fotosito, senza considerare il colore.
2. Dal modo in cui quella luce cambia, Bayerz ricava in che direzione corre il dettaglio, quanto è
   forte e quanto segue chiaramente una sola direzione. Insieme formano 96 casi.
3. Ogni caso ha i suoi pesi per i 9 × 9 fotositi intorno. Due somme pesate danno i due colori
   mancanti.

Fa tutto in una sola volta, senza nulla da ripetere o confrontare dopo, e questo si adatta bene a
una scheda grafica. Scegliere un filtro in base alla direzione del dettaglio è un'idea nota, mentre
i casi, i pesi e il codice sono nostri.

## Da dove vengono i pesi

Abbiamo preso 24 foto pubbliche di fotocamere Bayer ad alta risoluzione, le abbiamo sviluppate e le
abbiamo rimpicciolite di due o tre volte. In un'immagine ridotta così, i tre colori sono noti in
ogni pixel. Ci abbiamo applicato un mosaico X-Trans, buttando via due colori su tre, e abbiamo
calcolato i pesi che li ricostruiscono meglio.

È un normale calcolo ai minimi quadrati, senza reti neurali. Il risultato è una tabella di 96 KB, e
se la rifai dalle stesse foto ottieni lo stesso file, byte per byte. Le foto sono elencate in
`THIRD_PARTY.md`, e lo strumento è `zig build xtrans-fit`.

## I risultati

Questi sono i risultati su altre 7 foto, che non abbiamo usato per i pesi. I valori più alti sono
migliori.

| Metodo | Tutto | Dettaglio fine |
| --- | --- | --- |
| X-Trans di Bayerz | 39,8 dB | 34,9 dB |
| Markesteijn, tre passaggi | 38,7 dB | 33,7 dB |

Sulle stesse foto, un sensore Bayer con la [demosaicizzazione abituale di
Bayerz](../modules/demosaic.md) dà 40,3 dB. Quindi X-Trans resta un po' più difficile da
ricostruire, ma di poco.

Su una Radeon RX 6650 XT, passare dai dati del sensore al colore completo richiede 0,19 s per 26
megapixel e 0,29 s per 40. È più lento che con Bayer, dove 24 megapixel richiedono 0,08 s.

Sono misure nostre, su un piccolo gruppo di foto rimpicciolite, quindi prendile come un'indicazione.
Abbiamo anche guardato al 100 % dei ritagli dalle 37 fotocamere, cercando labirinti e falsi colori,
e non ne abbiamo trovati.

## Dove abbiamo sbagliato

- **I colori cambiano posto.** Uno schema X-Trans è fatto di blocchi di 3 × 3, e rosso e blu si
  scambiano di posto da un blocco all'altro. La ricostruzione delle alte luci usava ovunque i colori
  del primo blocco, e se n'è accorto un test.
- **I bordi.** Vicino al bordo, la scheda grafica e il processore sceglievano vicini diversi. Ora
  entrambi prendono il fotosito più vicino.

## Il resto dello sviluppo

La riduzione rumore raw, l'aberrazione cromatica laterale e il raggio automatico della nitidezza di
acquisizione sono arrivati una versione dopo (0.14.11), grazie a un'osservazione. Un blocco di 3 × 3
fotositi ha cinque verdi, due rossi e due blu, e tutti e tre i gruppi sono centrati nel mezzo del
blocco. Quindi puoi confrontare i colori medi di due blocchi qualsiasi, anche dove rosso e blu si
sono scambiati di posto.

- La **[riduzione rumore raw](../modules/denoise.md)** confronta blocchi di 3 × 3, mentre su Bayer
  confronta blocchi di 2 × 2. Su due foto di cui si conoscono i colori, con molto rumore aggiunto,
  si passa da 27,7 a 36,6 dB. Le stesse foto su uno schema Bayer passano da 28,3 a 36,8.
- L'**[aberrazione cromatica](../modules/chromatic-aberration.md)** misura lo spostamento dalla foto
  stessa. Le fotocamere Fujifilm scrivono i loro valori nel file, quindi abbiamo potuto confrontare,
  e su quasi tutte quelle provate le due curve hanno la stessa forma.
- La **[nitidezza di acquisizione](../modules/capture-sharpening.md)** misura il suo raggio da punti
  di luce centrati sul verde nel mezzo di un blocco. Ce ne sono di meno, quindi il raggio fisso
  viene usato su più foto.
