# AgX

Trasforma la luce della scena in un'immagine per il tuo schermo: quanta luce conservare, come i toni
passano dal nero al bianco e lo stile finale.

**Nella camera oscura:** SVILUPPO (Base) · **Chiave** `agx` · una volta sola · sempre attivo · senza maschera

## Cosa fa

Fino a questo punto Bayerz lavora sulla luce della scena, che non ha un limite massimo. Uno schermo,
invece, va da un nero a un bianco e non oltre. AgX decide come far entrare l'una nell'altro:

- quale luce diventa **bianca** e quale **nera** (la gamma d'ingresso);
- con quanta gradualità i toni arrivano al nero e al bianco, e quanto contrasto hanno quelli medi
  (la curva);
- quanto è colorato e luminoso il risultato (lo stile).

Schiarendosi, i colori molto luminosi e saturi tendono al bianco, come sulla pellicola, invece di
diventare macchie uniformi. Da solo AgX dà un'immagine volutamente morbida e naturale, che è un buon
punto di partenza da modellare. Se lasci tutti i controlli ai valori predefiniti, la curva è
esattamente quella di AgX. Perché questo passaggio venga per ultimo è spiegato in [La luce della
scena](../how-it-works/scene-referred.md).

## Quando usarlo

- **Le alte luci sembrano grigie o spente, o le ombre troppo chiare**: restringi la gamma con
  **Gamma automatica**, o a mano con Esposizione del bianco ed Esposizione del nero.
- **Un cielo chiaro è bruciato**: alza Esposizione del bianco, così c'è posto per più luce prima del
  bianco.
- **La foto sembra piatta**: alza Contrasto.
- **I colori sono troppo intensi o troppo spenti**: usa Saturazione. A −100 la foto è in bianco e
  nero.
- **Vuoi tutto più chiaro o più scuro senza spostare gli estremi**: usa Luminosità. Se è il soggetto
  a essere troppo scuro o troppo chiaro, comincia dall'[esposizione](exposure.md).

## Gamma d'ingresso

La gamma d'ingresso stabilisce quale luce della scena diventa bianca e quale nera, in stop rispetto
a un grigio medio. Se la restringi si spostano i due estremi, mentre il grigio medio conserva la sua
luminosità.

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Esposizione del bianco (`white`) | da 0,5 a 20 EV | 6,5 | La luce mostrata come bianco, in stop sopra un grigio medio. Abbassandola, le alte luci si schiariscono e se ne bruciano di più. |
| Esposizione del nero (`black`) | da −20 a −0,5 EV | −10 | La luce mostrata come nero, in stop sotto un grigio medio. Alzandola, le ombre diventano più profonde. |
| Scala della gamma (`range_scaling`), avanzato | da −50 a +100 % | 0 | Allarga (o restringe) insieme il bianco e il nero. |

**Gamma automatica**, il pulsante sotto la gamma, legge la foto con le modifiche fatte fino a quel
momento, sviluppata a metà dimensione, e imposta il bianco e il nero in modo che la luce più chiara
cada vicino al bianco e la più scura vicino al nero. Esclude lo 0,05 % dei pixel più chiari e lo 0,1
% dei più scuri, così non sono pochi riflessi o qualche pixel nerissimo a decidere la gamma.

Ci sono due casi particolari. Se le ombre sono troppo profonde perché la curva possa schiarirle, il
nero resta a −20. Se la luce più chiara della foto è sotto il grigio medio, il bianco resta a 0,5, e
conviene schiarire la foto con l'esposizione.

Il calcolo avviene sulla scheda grafica insieme alle viste della foto e richiede circa 0,2 s per 20
megapixel; intanto sotto il pulsante leggi «Lettura della foto…». Se stai guardando una maschera, legge
comunque la foto modificata e non l'immagine gialla.

## Curva

La curva ha la forma di una S. La parte centrale è dritta e passa per un tono chiamato **perno**;
più in basso il **piede** piega le ombre verso il nero, più in alto la **spalla** piega le alte luci
verso il bianco.

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Contrasto (`contrast`) | da −100 a +100 | 0 | La pendenza dei toni medi. +100 è il doppio di quella di AgX, −100 la metà. |
| Perno (`pivot`) | da −3 a +3 EV | 0 | Il tono intorno a cui ruota la curva, in stop rispetto a un grigio medio. Conserva la sua luminosità, mentre i toni più scuri e più chiari si allontanano tra loro. |
| Piede (`toe`) | da 0,5 a 10 | 2,65 | Il passaggio dalle ombre al nero. Con valori più alti la curva resta dritta più a lungo e si piega più tardi, in modo più brusco. |
| Spalla (`shoulder`) | da 0,5 a 10 | 2,54 | Il passaggio dalle alte luci al bianco. Con valori più alti la curva resta dritta più a lungo e si piega più tardi, in modo più brusco. |
| Uscita del perno (`pivot_output`), avanzato | da −2 a +2 EV | 0 | La luminosità del perno sullo schermo: toni medi più chiari o più scuri, senza toccare gli estremi. |
| Inizio del piede (`toe_start`), avanzato | da 0 a 100 % | 0 | Quanta parte del tratto tra il perno e il nero resta dritta prima che cominci il piede. |
| Inizio della spalla (`shoulder_start`), avanzato | da 0 a 100 % | 0 | Lo stesso, tra il perno e il bianco. |
| Nero di destinazione (`target_black`), avanzato | da 0 a 15 % | 0 | Il tono più scuro mostrato dallo schermo. Sopra 0 i neri si schiariscono, per un aspetto sbiadito. |
| Bianco di destinazione (`target_white`), avanzato | da 20 a 100 % | 100 % | Il tono più chiaro mostrato dallo schermo. Sotto 100 i bianchi non arrivano al massimo. |

## Stile

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Saturazione (`saturation`) | da −100 a +100 % | 0 | L'intensità dei colori rispetto a quella di AgX. −100 è bianco e nero, +100 il doppio. |
| Luminosità (`brightness`) | da −100 a +100 | 0 | Rende l'immagine finita più chiara o più scura, senza spostare il nero e il bianco. |
| Mantieni la tonalità (`preserve_hue`) | da 0 a 100 % | 0 | Quanto conservare della tonalità originale dove la curva la sposterebbe, come nei cieli chiari che virano al ciano o nel fuoco che vira al giallo. |

Il pannello di AgX mostra anche il metodo con cui [Alte luci](highlights.md) ricostruisce la luce
bruciata. Con un clic apri quel modulo.

## Come funziona

AgX legge la luce su una scala logaritmica, in stop, dall'Esposizione del nero all'Esposizione del
bianco. Prima della curva attenua leggermente i colori più saturi, ed è questo che permette a una
luce intensa e satura di sfumare verso il bianco invece di bloccarsi su un colore uniforme. Dopo la
curva i colori tornano alla loro intensità, e il risultato viene convertito in sRGB per lo schermo.

AgX è un lavoro di Troy Sobotka, diventato noto soprattutto con Blender. Bayerz usa i numeri della
sua forma analitica pubblicata (vedi il file `THIRD_PARTY.md` del progetto) e, per i controlli
descritti qui sopra, una curva parametrica propria.

## Il suo posto nella pipeline

Per ultimo, dopo le [esposizioni](exposure.md) con maschera e prima che l'immagine venga codificata
per lo schermo o per un file. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF auto-range
bayerz edit photo.ORF set agx.contrast=30 agx.saturation=15
bayerz edit photo.ORF set agx.black=-7 agx.toe=1.8       # ombre più profonde e morbide
bayerz edit photo.ORF set agx.saturation=-100            # bianco e nero
```
