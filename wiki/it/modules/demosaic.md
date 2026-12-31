# Demosaicizzazione

Dà a ogni pixel tutti i suoi colori, a partire dall'unico registrato dal sensore, ed elimina i falsi
colori che possono restare nei dettagli molto fini.

**Nella camera oscura:** SVILUPPO, dentro **Sensore** (Raw) · **Chiave** `demosaic` · una volta sola · sempre attiva · senza maschera

## Cosa fa

Per via del filtro di Bayer davanti al sensore, ogni pixel registra un solo colore: rosso, verde o
blu. La demosaicizzazione guarda i pixel vicini e stima i due colori mancanti. Una stima grossolana
lascia contorni seghettati e bordi colorati nei dettagli fini, mentre una buona segue i contorni
della foto e mantiene il dettaglio nitido e pulito. Il mosaico è illustrato in [Dal sensore alla
foto](../how-it-works/sensor-to-picture.md).

Anche con una buona demosaicizzazione, i dettagli troppo fini per il mosaico (rocce e neve in
lontananza, rami, tessuti, reti) possono lasciare qualche **falso colore**, cioè puntini rossi e blu
che nella scena non c'erano. Sono più frequenti con i sensori senza filtro passa-basso, come quello
della OM-1. Il controllo **Falsi colori** li elimina.

Alcuni file non hanno un mosaico. In un **DNG lineare**, come quelli scritti dai telefoni e da
alcuni convertitori, e nello [small raw](../file-formats/supported-files.md#small-raws) di una
fotocamera (sRAW, mRAW, M, S) i pixel hanno già tutti i colori, perché la demosaicizzazione l'ha
fatta chi ha creato il file. In questi casi funziona solo Falsi colori. Un **sensore monocromatico**
(le Monochrom di Leica, la Pentax K-3 Mark III Monochrome) non ha filtri, e ogni fotosito è un pixel
grigio. La riga allora dice *Già eseguita* o *Monocromatico*.

## Quando usarla

Lascia **Falsi colori** su **Basso**, l'impostazione predefinita. Scegli **Alto** se al 100 % vedi
ancora puntini rossi o blu in una foto piena di dettagli fini. Scegli **Spento** per vedere il
risultato della sola demosaicizzazione, o per proteggere una linea di colore vero molto sottile,
come un filo rosso o un cavo largo un pixel.

## Controlli

Nella camera oscura sono linee della riga **Sensore** in SVILUPPO.

| Controllo | Chiave | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- | --- |
| Falsi colori | `false_colour` | Spento, Basso, Alto | Basso | Basso toglie i puntini rossi e blu in un passaggio; Alto in tre, per quelli ostinati; Spento lascia la demosaicizzazione com'è |
| Demosaicizzazione | — | RCD, X-Trans, Già eseguita, Monocromatico | dalla foto | Il metodo usato. È solo un'indicazione, perché dipende dal sensore |

## Come funziona

Bayerz usa un metodo della famiglia **RCD** (*ratio corrected demosaicing*, di Luis Sanz Rodríguez).
Per ogni pixel rosso o blu stima il verde da quattro direzioni, dà più peso a quelle in cui la foto
è più uniforme e combina verticale e orizzontale secondo l'andamento dei contorni. Il rosso e il blu
si ricavano poi come differenze dal verde, prima lungo le diagonali e poi attraverso i pixel verdi.
I pesi e il modo di riconoscere la direzione sono di Bayerz.

I **sensori X-Trans di Fujifilm** dispongono i filtri in uno schema di 6 × 6 invece che di 2 × 2, e
hanno bisogno di un metodo diverso. Bayerz stima prima quanto sono chiari i dintorni di ogni
fotosito, e da lì ricava in che direzione corre il dettaglio, quanto è marcato e quanto è chiara la
sua direzione. Ne risultano 96 casi possibili, ognuno con i suoi pesi, e i due colori mancanti sono
la somma pesata degli 81 fotositi intorno. I pesi non li abbiamo scelti a mano: sono quelli che
ricostruiscono meglio un insieme di fotografie di cui si conoscono i colori veri. Come l'abbiamo
realizzato, e che risultati dà, è raccontato in [Una demosaicizzazione per
X-Trans](../notes/x-trans.md).

Subito dopo vengono eliminati i falsi colori. Per ogni pixel, le differenze rosso − verde e blu −
verde vengono sostituite dalla loro **mediana** sui 3 × 3 pixel intorno. Un puntino isolato del
colore sbagliato è diverso da tutti i suoi vicini, quindi sparisce, mentre un colore condiviso da
una zona, o il confine tra due colori, resta. Il verde porta il dettaglio e non viene toccato,
quindi la foto rimane nitida esattamente come prima. Basso ripete questa operazione una volta, Alto
tre. Il rovescio della medaglia è che sbiadiscono anche i dettagli di colore veri, se sono larghi un
solo pixel. Su una foto da 20 MP richiede circa 5 ms (Basso) o 16 ms (Alto) sulla scheda grafica,
0,1 o 0,25 s senza.

Quando guardi una foto a metà della sua dimensione o meno, come succede quando la vedi intera su uno
schermo normale, la demosaicizzazione viene saltata. Ogni gruppo di 2 × 2 pixel del sensore, che
contiene un rosso, due verdi e un blu, diventa semplicemente un pixel (su X-Trans, usando qualche
fotosito in più intorno, con pesi propri). È molto più veloce, non produce falsi colori e a quella
dimensione l'aspetto è lo stesso. Il controllo Falsi colori conta quando ingrandisci e quando
esporti.

## Il suo posto nella pipeline

Dopo la [riduzione rumore raw](denoise.md) e prima delle [frange viola](chromatic-aberration.md),
della [nitidezza di acquisizione](capture-sharpening.md) e del colore iniziale. Vedi [La
pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```sh
bayerz edit photo.orf set demosaic.false_colour=high
bayerz render photo.orf -o photo.jpg --set demosaic.false_colour=off
```
