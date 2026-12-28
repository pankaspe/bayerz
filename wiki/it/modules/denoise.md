# Riduzione rumore raw

Toglie il rumore del sensore dalla foto prima della demosaicizzazione, leggendo dalla foto stessa quanto ce n'è.

**Nella camera oscura:** SVILUPPO (Raw) · **Chiave** `denoise` · spenta finché non scegli un preset · senza maschera

## Che cosa fa

Ogni foto porta con sé un po' di rumore: la grana e i puntini colorati che vedi nelle zone scure, e ovunque agli ISO alti. La riduzione del rumore lo toglie conservando i bordi e il dettaglio fine. Lavora sui dati del sensore, prima della
[demosaicizzazione](demosaic.md), così il rumore non diventa mai quei labirinti colorati in cui la demosaicizzazione lo trasforma.

Non devi dirle quanto è rumorosa la foto. Bayerz legge il rumore dalla foto stessa: nelle sue zone più uniformi, a ogni livello di luce, misura quanto si disperdono i pixel. Funziona con qualunque fotocamera.

Il rumore di luminosità e quello di colore sono trattati separatamente. Il rumore di colore (i puntini colorati) sta male in qualunque quantità, quindi viene tolto tutto. Un po' di rumore di luminosità somiglia alla grana di una pellicola e tiene
viva la texture della foto, quindi all'inizio ne resta un quinto, come una fine grana grigia.

Funziona anche sui sensori **X-Trans** di Fujifilm, in blocchi di 3 × 3 fotositi invece di 2 × 2. Lì richiede circa il doppio del tempo per lo stesso numero di megapixel.

Non viene usata sui file senza mosaico (DNG lineari, small raw delle fotocamere, sensori monocromatici): lì il rumore non è più quello che sa leggere. La riga lo dice.

## Quando usarla

- **Accendila** per le foto scattate a ISO 800 e oltre, o con zone scure che schiarisci molto.
- **Comincia dai valori predefiniti**: tolgono tutto il rumore di colore e quasi tutto quello di luminosità.
- **Abbassa Luminanza** se la foto sembra troppo liscia, come plastica; **alzala** per un aspetto più pulito.
- **Alza Intensità** se agli ISO molto alti resta del rumore; **abbassala** per conservare di più la texture fine della foto.
- **Avanzate:** alza **Dettaglio** per conservare più texture fine nella luminosità; abbassa **Rumore grossolano** solo se le zone ampie e morbide sembrano troppo piatte.

## Preset

**Spento**, **Basso**, **Medio** e **Alto** stanno uno accanto all'altro in cima al modulo. Spento è la scelta iniziale e non costa niente; Medio sono i valori predefiniti dei controlli. Un clic su Basso, Medio o Alto imposta tutti i controlli in un
colpo e accende il modulo: una sola voce della cronologia, tolta da un solo `Ctrl+Z`. Poi muovi i cursori a piacere: appena uno si sposta, nessuno dei tre è illuminato.

| Preset | Luminanza | Colore | Intensità | Dettaglio | Rumore grossolano |
| --- | --- | --- | --- | --- | --- |
| Basso | 60 % | 100 % | 75 % | 45 % | 100 % |
| Medio | 80 % | 100 % | 100 % | 30 % | 100 % |
| Alto | 90 % | 100 % | 140 % | 20 % | 100 % |

Il rumore viene letto da ogni foto, quindi lo stesso preset segue l'ISO e il sensore: Medio su una foto a ISO 800 toglie molto meno che su una a ISO 12800. I valori sono stati scelti a occhio su ritagli al 100 % di foto della OM System OM-1 da ISO 800
a 12800.

## Foto più vecchie con una riduzione del rumore con maschera

Dalla 0.11.6 alla 0.11.12 si poteva aggiungere una riduzione del rumore con una maschera. Ora la Riduzione rumore raw lavora solo su tutta la foto, in SVILUPPO; una foto che ne contiene una con maschera si sviluppa ancora come prima (ognuna è una
riduzione in più, il cui risultato prende il posto di quella principale dentro la sua maschera). È elencata tra le regolazioni con una nota; la **×** nella sua riga la toglie. Dalla riga di comando si possono ancora impostare (`bayerz edit … mask denoise:NAME …`).

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Luminanza (`luminance`) | da 0 a 100 % | 80 % | Quanto rumore di luminosità viene tolto. Ciò che resta è una fine grana grigia. |
| Colore (`colour`) | da 0 a 100 % | 100 % | Quanto rumore di colore (i puntini colorati) viene tolto. |
| Intensità (`strength`) | da 0 a 200 % | 100 % | Quanto rumore si suppone che ci sia: 100 % è quello che la foto mostra; 200 % lavora come se fosse il doppio (più liscio, meno dettaglio). |
| Dettaglio (`detail`), avanzato | da 0 a 100 % | 30 % | Quanta texture fine si conserva nella luminosità: più alto tiene più dettaglio, e un po' più di rumore. |
| Rumore grossolano (`coarse`), avanzato | da 0 a 100 % | 100 % | Quanto rumore grossolano viene tolto: le macchie morbide larghe qualche pixel che lasciano gli ISO alti. |

I file delle modifiche scritti prima della 0.11.4 avevano un controllo per la grana conservata; si aprono con Luminanza a 100 % meno quel valore, che dà la stessa immagine.

## Come funziona

1. **Il rumore viene misurato.** In un sensore il rumore cresce con la luce (rumore fotonico) sopra una parte fissa (rumore di lettura). Bayerz misura entrambe dai blocchi più uniformi della foto e ci fa passare una retta. Sulla OM-1 il rumore misurato
   cresce con l'ISO come deve: il doppio dell'ISO, il doppio della varianza del rumore.
2. **I pixel del sensore vengono presi a gruppi di quattro** (rosso, due verdi, blu: un quadrato del filtro colorato) e trasformati in una luminosità e tre differenze di colore. Ogni passo qui sotto tratta i quattro insieme, con gli stessi pesi: i bordi
   dei tre colori restano nello stesso punto, così la demosaicizzazione non ne fa delle scalette.
3. **Le zone simili vengono mediate** (un filtro *non locale*). Per ogni gruppo Bayerz cerca lì vicino i punti il cui piccolo intorno gli somiglia, e ne fa la media, ognuno pesato per quanto è simile. Le differenze sono lette in unità del rumore atteso in
   quel punto, così le zone scure e quelle chiare sono trattate allo stesso modo. Ne esce una prima stima pulita.
4. **Un secondo passaggio decide quanto pulire ogni gruppo** (un passo di *Wiener*, come nel metodo NL-Bayes). Cerca di nuovo i punti simili, ora sulla stima pulita, quindi li trova con più sicurezza, e toglie solo ciò che è rumore: dove l'intorno varia più
   del rumore, il dettaglio resta. Dettaglio abbassa il rumore che questo passo suppone nella luminosità.
5. **Lo stesso viene fatto a metà dimensione**, dove il rumore è la metà e una ricerca arriva due volte più lontano, e viene aggiunto il suo cambiamento delle forme grossolane (Rumore grossolano): nelle zone uniformi non restano macchie.
6. **Luminanza e Colore decidono quanto si tiene del cambiamento**, separatamente per luminosità e colore.

Quando la foto è mostrata a un quarto della sua dimensione o meno (la foto intera nella camera oscura) lavora solo il passo a metà dimensione: il rumore più fine sparisce già mostrandola in piccolo, e costa un quarto del lavoro. La catena completa lavora quando
ingrandisci e quando esporti.

Sulla scheda grafica richiede circa 0,24 secondi per una foto da 20 megapixel, e circa 60 ms per la foto intera mostrata sullo schermo.

## Il suo posto nella pipeline

Dopo i [pixel caldi](hot-pixels.md), le [alte luci](highlights.md) e l'[aberrazione cromatica](chromatic-aberration.md), prima della [demosaicizzazione](demosaic.md); quelle con una maschera subito dopo quella propria del modulo. Fa parte della prima parte della
catena, quella che viene conservata: muovere un suo cursore, o la maschera di una riduzione, sviluppa di nuovo la foto dall'inizio. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF on denoise                      # accendila
bayerz edit photo.ORF set denoise.luminance=70        # lascia più grana
bayerz render photo.ORF -o test.jpg --set denoise.strength=130   # prova, senza salvare
bayerz edit photo.ORF set denoise:sky.strength=150    # una seconda riduzione, di nome sky
bayerz edit photo.ORF mask denoise:sky add hue 200 215 265 285   # dove agisce
```
