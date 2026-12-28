# Demosaicizzazione

Trasforma il mosaico di colori singoli del sensore in pixel a colori pieni, e toglie i falsi colori che lascia sul dettaglio molto fine.

**Nella camera oscura:** SVILUPPO, dentro **Sensore** (Raw) · **Chiave** `demosaic` · una volta sola · sempre attiva · senza maschera

## Che cosa fa

Ogni pixel del sensore registra un solo colore, rosso, verde o blu, attraverso il filtro di Bayer che ha davanti. La demosaicizzazione stima i due colori mancanti di ogni pixel dai suoi vicini. Fatta in modo ingenuo, i bordi diventano seghettati e il dettaglio fine
prende frange di colore; fatta bene, segue i bordi della foto, così il dettaglio resta nitido e pulito. Il disegno in [Dal sensore alla foto](../how-it-works/sensor-to-picture.md) mostra il mosaico.

Anche fatta bene, il dettaglio più fine di ciò che il mosaico riesce a distinguere (rocce e neve lontane, rami, tessuti, reti) lascia qualche **falso colore**: puntini rossi e blu che nella scena non c'erano. I sensori senza filtro passa-basso, come quello della OM-1,
ne fanno di più. **Falsi colori** li toglie.

Alcuni file non contengono un mosaico. Un **DNG lineare**, come quelli che scrivono i telefoni e alcuni convertitori, ha già i pixel a colori pieni, e così lo [small raw](../file-formats/supported-files.md#small-raws) di una fotocamera (sRAW, mRAW, M, S): la
demosaicizzazione l'ha fatta chi ha creato il file, e qui funziona ancora solo Falsi colori. Un **sensore monocromatico** (le Monochrom di Leica, la Pentax K-3 Mark III Monochrome) non ha filtri: ogni fotosito è un pixel di grigio. La riga dice allora *Già fatta* o
*Monocromatico*.

## Quando usarla

Lascia **Falsi colori** su **Basso**, la scelta iniziale. Scegli **Alto** se al 100 % vedi ancora puntini rossi o blu su una foto piena di dettagli fini; scegli **Spento** per vedere che cosa dà la demosaicizzazione da sola, o su una foto in cui una linea sottile di colore
vero (un filo rosso, un cavo colorato largo un pixel) deve tenere tutto il suo colore.

## Controlli

Nella camera oscura sono linee della riga **Sensore** in SVILUPPO.

| Controllo | Chiave | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- | --- |
| Falsi colori | `false_colour` | Spento, Basso, Alto | Basso | Basso toglie i puntini rossi e blu in un passaggio; Alto in tre, per quelli ostinati; Spento lascia la demosaicizzazione com'è |
| Demosaicizzazione | — | RCD, X-Trans, Già fatta, Monocromatico | dalla foto | Il metodo, solo mostrato: lo decide il sensore della foto |

## Come funziona

Bayerz usa un metodo della famiglia **RCD** (*ratio corrected demosaicing*, di Luis Sanz Rodríguez). Per ogni pixel rosso o blu stima il verde dalle quattro direzioni, pesa ogni stima in base a quanto la foto è uniforme da quella parte, e mescola verticale e orizzontale
secondo la direzione dei bordi. Rosso e blu seguono poi come differenze dal verde, prima lungo le diagonali, poi attraverso i pixel verdi. I pesi e il modo di riconoscere la direzione sono di Bayerz.

I **sensori X-Trans di Fujifilm** dispongono i filtri in uno schema di 6 × 6 invece di 2 × 2, e hanno un metodo tutto loro. Bayerz stima prima quanto è chiaro ciò che circonda ogni fotosito, e da lì legge in che direzione corre il dettaglio, quanto è forte e quanto è
chiara quella direzione. Per ognuno dei 96 casi ha un insieme di pesi, e i due colori mancanti sono la somma pesata degli 81 fotositi intorno. I pesi non sono stati scelti a mano: sono quelli che ricostruiscono meglio un insieme di fotografie di cui si conoscono i colori
veri. Com'è nato e quanto vale è raccontato in [Una demosaicizzazione per X-Trans](../notes/x-trans.md).

Poi, sulla stessa luce, vengono tolti i falsi colori: per ogni pixel le differenze di colore rosso − verde e blu − verde sono sostituite dalla loro **mediana** sui 3 × 3 pixel intorno. Un puntino isolato di un colore sbagliato è un'eccezione tra i suoi vicini e sparisce; un
colore condiviso da una zona, o il bordo tra due colori, è ciò che ha la maggior parte dei vicini e resta. Il verde, che porta il dettaglio, non viene mai toccato, quindi la foto resta nitida esattamente com'era. Basso lo fa una volta, Alto tre. Il prezzo è un dettaglio di colore
sottile un pixel: sbiadisce come farebbe un puntino. Su una foto da 20 MP costa circa 5 ms (Basso) o 16 ms (Alto) sulla scheda grafica, 0,1 o 0,25 s senza.

Quando la foto è mostrata a metà dimensione o meno (una foto intera su uno schermo normale) la demosaicizzazione viene saltata: ogni gruppo di 2 × 2 pixel del sensore, che contiene rosso, due verdi e blu, diventa semplicemente un pixel (su X-Trans, da qualche fotosito in più
intorno, con pesi propri). È molto più veloce, non ha falsi colori, e a quella dimensione l'aspetto è lo stesso. I falsi colori agiscono quando ingrandisci e quando esporti.

## Il suo posto nella pipeline

Dopo la [riduzione rumore raw](denoise.md), prima delle [frange viola](chromatic-aberration.md), della [nitidezza di acquisizione](capture-sharpening.md) e del colore d'ingresso. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```sh
bayerz edit photo.orf set demosaic.false_colour=high
bayerz render photo.orf -o photo.jpg --set demosaic.false_colour=off
```
