# Riduzione rumore raw

Elimina il rumore del sensore prima della demosaicizzazione, misurando sulla foto stessa quanto ce
n'è.

**Nella camera oscura:** SVILUPPO (Raw) · **Chiave** `denoise` · spenta finché non scegli un preset · senza maschera

## Cosa fa

Ogni foto ha un po' di rumore. Si vede come grana e puntini colorati nelle zone scure, e ovunque
agli ISO alti. Questo modulo lo elimina e conserva i contorni e i dettagli fini. Lavora sui dati del
sensore, prima della [demosaicizzazione](demosaic.md), che altrimenti trasformerebbe il rumore in
piccoli labirinti colorati.

Non devi indicare quanto è rumorosa la foto. Bayerz guarda le zone più uniformi e misura quanto
variano i pixel a ogni livello di luce, quindi funziona con qualsiasi fotocamera.

Il rumore di luminosità e quello di colore vengono trattati separatamente. Quello di colore, cioè i
puntini colorati, è sgradevole in qualsiasi quantità e viene eliminato del tutto. Un po' di rumore
di luminosità, invece, somiglia alla grana della pellicola ed evita che la foto sembri artificiale,
quindi per impostazione predefinita ne resta un quinto, come una fine grana grigia.

Funziona anche sui sensori **X-Trans** di Fujifilm, in blocchi di 3 × 3 fotositi invece che di 2 ×
2, e lì richiede circa il doppio del tempo a parità di megapixel.

Sui file senza mosaico (DNG lineari, small raw delle fotocamere, sensori monocromatici) non viene
usata, perché il loro rumore non ha più la forma che questo modulo sa misurare. Lo leggi nella riga.

## Quando usarla

- **Accendila** per le foto scattate a ISO 800 e oltre, o quando schiarisci molto le zone scure.
- **Comincia dai valori predefiniti**, che eliminano tutto il rumore di colore e quasi tutto quello
  di luminosità.
- **Abbassa Luminanza** se la foto sembra troppo liscia, come plastica, o **alzala** per un aspetto
  più pulito.
- **Alza Intensità** se a ISO molto alti resta del rumore, o **abbassala** per conservare di più le
  texture fini.
- Sotto **Avanzate**, alza **Dettaglio** per conservare più texture fine nella luminosità. Abbassa
  **Rumore grossolano** solo se le zone ampie e morbide sembrano troppo piatte.

## Preset

In cima al modulo trovi **Spento**, **Basso**, **Medio** e **Alto** uno accanto all'altro. Spento è
l'impostazione iniziale e non richiede tempo, Medio corrisponde ai valori predefiniti dei controlli.
Con un clic su Basso, Medio o Alto imposti tutti i controlli insieme e accendi il modulo. È una sola
voce della cronologia, quindi basta un `Ctrl+Z` per annullare. Da lì puoi muovere i cursori come
preferisci; appena ne sposti uno, nessuno dei tre resta illuminato.

| Preset | Luminanza | Colore | Intensità | Dettaglio | Rumore grossolano |
| --- | --- | --- | --- | --- | --- |
| Basso | 60 % | 100 % | 75 % | 45 % | 100 % |
| Medio | 80 % | 100 % | 100 % | 30 % | 100 % |
| Alto | 90 % | 100 % | 140 % | 20 % | 100 % |

Poiché il rumore viene misurato su ogni foto, un preset si adatta all'ISO e al sensore: Medio toglie
molto meno da una foto a ISO 800 che da una a ISO 12800. Abbiamo scelto i valori a occhio, su
ritagli al 100 % di foto della OM System OM-1 da ISO 800 a 12800.

## Foto più vecchie con una riduzione del rumore con maschera

Dalla 0.11.6 alla 0.11.12 si poteva aggiungere una riduzione del rumore con una maschera. Ora la
Riduzione rumore raw lavora solo sulla foto intera, in SVILUPPO, ma le foto che ne contengono una
con maschera si sviluppano come prima (ognuna è una riduzione in più, il cui risultato sostituisce
quello principale dentro la sua maschera). La trovi tra le regolazioni, con una nota, e con la **×**
della sua riga la elimini. Dalla riga di comando si possono ancora impostare (`bayerz edit … mask
denoise:NAME …`).

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Luminanza (`luminance`) | da 0 a 100 % | 80 % | Quanto rumore di luminosità eliminare. Quello che resta è una fine grana grigia. |
| Colore (`colour`) | da 0 a 100 % | 100 % | Quanto rumore di colore (i puntini colorati) eliminare. |
| Intensità (`strength`) | da 0 a 200 % | 100 % | Quanto rumore considerare: 100 % è quello misurato sulla foto; con 200 % il modulo lavora come se fosse il doppio (più liscio, con meno dettaglio). |
| Dettaglio (`detail`), avanzato | da 0 a 100 % | 30 % | Quanta texture fine conservare nella luminosità. Alzandolo resta più dettaglio, e un po' più di rumore. |
| Rumore grossolano (`coarse`), avanzato | da 0 a 100 % | 100 % | Quanto rumore grossolano eliminare, cioè le macchie morbide larghe qualche pixel tipiche degli ISO alti. |

I file delle modifiche scritti prima della 0.11.4 avevano un controllo per la grana da conservare.
Si aprono con Luminanza a 100 % meno quel valore, che dà la stessa immagine.

## Come funziona

1. **Misurare il rumore.** Il rumore di un sensore ha una parte fissa (rumore di lettura) e una che
   cresce con la luce (rumore fotonico). Bayerz le misura entrambe nei blocchi più uniformi della
   foto e ne ricava una retta. Sulla OM-1 il rumore cresce con l'ISO come ci si aspetta:
   raddoppiando l'ISO, raddoppia la sua varianza.
2. **Raggruppare i pixel a quattro a quattro.** Ogni quadrato del filtro colorato (rosso, due verdi,
   blu) viene trasformato in una luminosità e tre differenze di colore. Tutti i passaggi successivi
   trattano i quattro insieme, con gli stessi pesi, così i contorni dei tre colori restano nello
   stesso punto e la demosaicizzazione non li trasforma in scalette.
3. **Fare la media delle zone simili** (un filtro *non locale*). Per ogni gruppo Bayerz cerca nei
   dintorni i punti con un intorno somigliante e ne fa la media, dando più peso ai più simili. Le
   differenze vengono confrontate con il rumore previsto in quel punto, quindi le zone scure e
   quelle chiare sono trattate allo stesso modo. Ne risulta una prima stima pulita.
4. **Decidere quanto pulire ogni gruppo** (un passaggio di *Wiener*, come nel metodo NL-Bayes). Una
   seconda ricerca trova di nuovo i punti simili, questa volta sulla stima pulita, dove si
   riconoscono meglio. Elimina soltanto il rumore: dove l'intorno varia più di quanto farebbe il
   rumore, il dettaglio resta. Il controllo Dettaglio riduce il rumore previsto da questo passaggio
   nella luminosità.
5. **Ripetere tutto a metà dimensione.** Qui il rumore è la metà e la ricerca arriva due volte più
   lontano. Quello che cambia nelle forme grandi viene aggiunto al risultato (Rumore grossolano),
   così nelle zone uniformi non restano macchie.
6. **Applicare Luminanza e Colore**, che decidono quanto tenere del cambiamento, separatamente per
   luminosità e colore.

Quando vedi la foto a un quarto della sua dimensione o meno, come succede nella camera oscura quando
è mostrata per intero, lavora solo il passaggio a metà dimensione. Rimpicciolire la foto attenua già
il rumore più fine, e il lavoro è un quarto. La catena completa entra in funzione quando ingrandisci
e quando esporti.

Sulla scheda grafica una foto da 20 megapixel richiede circa 0,24 secondi, e circa 60 ms quando è
mostrata per intero sullo schermo.

## Il suo posto nella pipeline

Dopo i [pixel caldi](hot-pixels.md), le [alte luci](highlights.md) e l'[aberrazione
cromatica](chromatic-aberration.md), e prima della [demosaicizzazione](demosaic.md). Le riduzioni
con maschera vengono subito dopo quella principale. Appartiene alla parte iniziale della catena,
quella che resta pronta mentre modifichi, quindi se muovi un suo cursore, o la maschera di una
riduzione, la foto viene sviluppata di nuovo dall'inizio. Vedi [La
pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF on denoise                      # accendila
bayerz edit photo.ORF set denoise.luminance=70        # lascia più grana
bayerz render photo.ORF -o test.jpg --set denoise.strength=130   # prova, senza salvare
bayerz edit photo.ORF set denoise:sky.strength=150    # una seconda riduzione, di nome sky
bayerz edit photo.ORF mask denoise:sky add hue 200 215 265 285   # dove agisce
```
