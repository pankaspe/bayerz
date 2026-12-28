# Una demosaicizzazione per X-Trans

Come abbiamo scritto un metodo nostro per i sensori X-Trans di Fujifilm, e quanto vale. Dicembre 2026.

## Il problema

Quasi tutti i sensori ripetono un quadrato di 2 × 2 colori, il [filtro di Bayer](../how-it-works/sensor-to-picture.md). X-Trans di Fujifilm ne ripete uno di 6 × 6. Più di metà dei suoi fotositi sono verdi, e alcuni rossi e blu non hanno vicino nessun altro del loro colore. Ciò che Bayerz faceva per i sensori Bayer non vale: conta sul
trovare ogni colore a un passo di distanza.

La risposta abituale è il metodo di Markesteijn. Ricostruisce l'immagine più volte, una per ogni direzione in cui può correre il dettaglio, e per ogni pixel tiene la direzione che è venuta più uniforme.

## Che cosa abbiamo provato

Abbiamo misurato tre strade su fotografie di cui si conoscono i colori veri.

1. **Quella di Markesteijn**, in tre passaggi, come riferimento.
2. **Il colore dalle frequenze.** Su un mosaico regolare il colore sta a frequenze fisse, separate dalla luce, e da lì si può filtrare. È rimasta molto indietro, intorno ai 36 dB.
3. **Pesi imparati da fotografie.** Ogni colore mancante è una somma pesata dei fotositi intorno, e i pesi sono quelli che danno l'errore più piccolo su immagini vere.

La terza è andata meglio di tutte, quindi abbiamo costruito quella.

## Come funziona

1. Un primo filtro stima quanto è chiaro intorno a ogni fotosito, lasciando da parte il colore.
2. Dalle pendenze di quella luce Bayerz legge tre cose: in che direzione corre il dettaglio, quanto è forte, e quanto chiaramente ha una sola direzione. Insieme fanno 96 casi.
3. Ogni caso ha i suoi pesi per i 9 × 9 fotositi intorno. Due somme pesate danno i due colori mancanti.

Non c'è niente da ripetere e niente da confrontare dopo, e questo va bene a una scheda grafica. Scegliere un filtro in base alla direzione del dettaglio è un'idea nota. I casi, i pesi e il codice sono nostri.

## Da dove vengono i pesi

Abbiamo preso 24 foto pubbliche di fotocamere Bayer ad alta risoluzione, le abbiamo sviluppate e rimpicciolite di due o tre volte. In un'immagine rimpicciolita così si conoscono tutti e tre i colori di ogni pixel. Ci abbiamo steso sopra un mosaico X-Trans, buttando via due colori su tre, e abbiamo chiesto quali pesi li
ricostruiscono meglio.

È un normale calcolo ai minimi quadrati, non una rete neurale. Il risultato è una tabella di 96 KB, e rifarla dalle stesse foto dà lo stesso file, byte per byte. Le foto sono elencate in `THIRD_PARTY.md`, e lo strumento è `zig build xtrans-fit`.

## Quanto vale

Su altre 7 foto, non usate per i pesi. Più alto è meglio.

| Metodo | Tutto | Dettaglio fine |
| --- | --- | --- |
| X-Trans di Bayerz | 39,8 dB | 34,9 dB |
| Markesteijn, tre passaggi | 38,7 dB | 33,7 dB |

Un sensore Bayer con la [demosaicizzazione abituale di Bayerz](../modules/demosaic.md) dà 40,3 dB sulle stesse foto. Quindi X-Trans resta un po' più difficile da ricostruire, ma la distanza è piccola.

Su una Radeon RX 6650 XT, passare dai dati grezzi ai colori pieni richiede 0,19 s per 26 megapixel e 0,29 s per 40. È più lento di Bayer, dove 24 megapixel richiedono 0,08 s.

Sono misure nostre, su un piccolo insieme di foto rimpicciolite. Sono un'indicazione, non una prova. Abbiamo anche guardato al 100 % dei ritagli delle 37 fotocamere, cercando labirinti e falsi colori, e non ne abbiamo trovati.

## Dove abbiamo sbagliato

- **I colori cambiano posto.** Uno schema X-Trans è fatto di blocchi di 3 × 3, e rosso e blu si scambiano da un blocco al successivo. La ricostruzione delle alte luci usava ovunque i colori del primo blocco. L'ha trovato un test.
- **I bordi.** Vicino al bordo la scheda e il processore sceglievano vicini diversi. Ora prendono entrambi il fotosito più vicino.

## Il resto della catena

La riduzione rumore raw, l'aberrazione cromatica laterale e il raggio automatico della nitidezza di acquisizione sono arrivati una versione dopo (0.14.11). Serviva una sola idea. Un blocco di 3 × 3 fotositi ha cinque verdi, due rossi e due blu, e tutti e tre i gruppi hanno il centro nel mezzo del blocco. Così i colori medi di due blocchi
qualsiasi si possono confrontare, anche dove rosso e blu si sono scambiati di posto.

- La **[riduzione rumore raw](../modules/denoise.md)** confronta blocchi di 3 × 3 dove su Bayer confronta blocchi di 2 × 2. Su due foto di cui si conoscono i colori, con molto rumore aggiunto, si passa da 27,7 a 36,6 dB. Le stesse foto su uno schema Bayer passano da 28,3 a 36,8.
- L'**[aberrazione cromatica](../modules/chromatic-aberration.md)** legge lo spostamento dalla foto. Le fotocamere Fujifilm scrivono i loro valori nel file, quindi abbiamo potuto confrontare: su quasi tutte le fotocamere provate le due curve hanno la stessa forma.
- La **[nitidezza di acquisizione](../modules/capture-sharpening.md)** legge il suo raggio dai punti di luce centrati sul verde nel mezzo di un blocco. Sono di meno, quindi più foto ripiegano sul raggio fisso.
