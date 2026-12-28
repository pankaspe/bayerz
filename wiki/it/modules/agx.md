# AgX

Forma l'immagine dalla luce della scena e la adatta al tuo schermo: la gamma di luce che conserva, la sua curva, e uno stile sopra.

**Nella camera oscura:** SVILUPPO (Base) · **Chiave** `agx` · una volta sola · sempre attivo · senza maschera

## Che cosa fa

Fino ad AgX, Bayerz lavora sulla luce della scena, che non ha un limite in alto. Uno schermo sì: ha un nero e un bianco massimo. AgX decide come la luce della scena viene distesa tra i due:

- quale luce diventa **bianca** e quale **nera** (la gamma d'ingresso);
- come i toni arrivano dolcemente al nero e al bianco, e quanto contrasto hanno i toni medi (la curva);
- quanto è colorato e luminoso il risultato (lo stile).

I colori molto luminosi e saturi vanno verso il bianco man mano che si schiariscono, come sulla pellicola, invece di diventare macchie piatte. Il risultato proprio di AgX è volutamente morbido e naturale: un punto di partenza da modellare,
non uno stile finito. Con ogni controllo al valore predefinito viene usata esattamente la curva di AgX. Perché tutto questo avviene alla fine è spiegato in [La luce della scena](../how-it-works/scene-referred.md).

## Quando usarlo

- **Le alte luci sembrano grigie o spente, o le ombre troppo alzate**: stringi la gamma con **Gamma automatica**, o a mano con Esposizione del bianco ed Esposizione del nero.
- **Un cielo chiaro è bruciato**: alza Esposizione del bianco, così sotto il bianco ci sta più luce.
- **La foto sembra piatta**: alza Contrasto.
- **Colori troppo forti o troppo deboli**: Saturazione. A −100 la foto è in bianco e nero.
- **Tutto più chiaro o più scuro senza toccare gli estremi**: Luminosità. Per la luminosità del soggetto, usa prima l'[esposizione](exposure.md).

## Gamma d'ingresso

Quale luce della scena diventa bianca e quale nera, in stop a partire da un grigio medio. Stringere la gamma sposta gli estremi, non i toni medi: un grigio medio mantiene la sua luminosità.

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Esposizione del bianco (`white`) | da 0,5 a 20 EV | 6,5 | La luce mostrata come bianco, in stop sopra un grigio medio. Più bassa alza le alte luci e ne lascia bruciare di più. |
| Esposizione del nero (`black`) | da −20 a −0,5 EV | −10 | La luce mostrata come nero, in stop sotto un grigio medio. Più alta rende le ombre più profonde. |
| Scala della gamma (`range_scaling`), avanzato | da −50 a +100 % | 0 | Allarga (o stringe) insieme il bianco e il nero. |

**Gamma automatica** (il pulsante sotto la gamma) legge la foto, sviluppata a metà dimensione con le tue modifiche fin lì, e imposta il bianco e il nero in modo che la sua luce più chiara cada vicino al bianco e la più scura vicino al
nero. Ignora lo 0,05 % di pixel più chiari e lo 0,1 % di più scuri, così qualche riflesso o pixel nerissimo non decide la gamma. Le ombre troppo profonde perché la curva le sollevi tengono il nero a −20; una foto la cui luce più chiara
è sotto un grigio medio tiene il bianco a 0,5 (schiariscila invece con l'esposizione). Lavora sulla scheda grafica insieme alle viste della foto (circa 0,2 s per 20 megapixel); sotto il pulsante si legge «Leggo la foto…» finché non ha
finito. Con la vista della maschera attiva legge comunque tutte le modifiche, non l'immagine gialla.

## Curva

La curva è una S: una parte centrale dritta intorno a un tono detto **perno**, un **piede** che piega le ombre verso il nero, una **spalla** che piega le alte luci verso il bianco.

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Contrasto (`contrast`) | da −100 a +100 | 0 | La pendenza dei toni medi. +100 è il doppio di quella di AgX, −100 la metà. |
| Perno (`pivot`) | da −3 a +3 EV | 0 | Il tono intorno a cui gira la curva, in stop da un grigio medio. Mantiene la sua luminosità mentre i toni più scuri e più chiari si allontanano. |
| Piede (`toe`) | da 0,5 a 10 | 2,65 | Come le ombre arrivano al nero. Più alto le tiene dritte più a lungo e le piega più tardi, con più decisione. |
| Spalla (`shoulder`) | da 0,5 a 10 | 2,54 | Come le alte luci arrivano al bianco. Più alto le tiene dritte più a lungo e le piega più tardi, con più decisione. |
| Uscita del perno (`pivot_output`), avanzato | da −2 a +2 EV | 0 | Dove cade il perno sullo schermo: toni medi più chiari o più scuri, con gli estremi fermi. |
| Inizio del piede (`toe_start`), avanzato | da 0 a 100 % | 0 | Quanta parte del tratto dal perno al nero resta dritta prima che il piede si pieghi. |
| Inizio della spalla (`shoulder_start`), avanzato | da 0 a 100 % | 0 | Lo stesso, dal perno al bianco. |
| Nero di destinazione (`target_black`), avanzato | da 0 a 15 % | 0 | Il più scuro che mostra lo schermo. Sopra 0 alza i neri: un aspetto sbiadito. |
| Bianco di destinazione (`target_white`), avanzato | da 20 a 100 % | 100 % | Il più chiaro che mostra lo schermo. Sotto 100 tiene i bianchi un po' spenti. |

## Stile

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Saturazione (`saturation`) | da −100 a +100 % | 0 | Colore in più rispetto a quello di AgX. −100 è bianco e nero, +100 il doppio del colore. |
| Luminosità (`brightness`) | da −100 a +100 | 0 | L'immagine formata più chiara o più scura, con il nero e il bianco fermi. |
| Conserva la tonalità (`preserve_hue`) | da 0 a 100 % | 0 | Quanto si conserva della tonalità della scena dove la curva la sposta: i cieli chiari che scivolano verso il ciano, il fuoco verso il giallo. |

Il pannello di AgX mostra anche il metodo con cui [Alte luci](highlights.md) ricostruisce la luce bruciata, e un clic lì sopra apre quel modulo.

## Come funziona

AgX legge la luce su una scala logaritmica, in stop, dall'Esposizione del nero all'Esposizione del bianco. Prima della curva i colori più saturi vengono portati un po' verso l'interno; è questo che permette a una luce intensa e satura di
andare verso il bianco invece di bloccarsi in un colore piatto. Poi viene la curva, poi i colori vengono riportati verso l'esterno, e il risultato diventa sRGB per lo schermo.

AgX è opera di Troy Sobotka, noto soprattutto grazie a Blender. Bayerz usa i numeri della sua forma analitica pubblicata (vedi il file `THIRD_PARTY.md` del progetto) e una curva parametrica propria per i controlli qui sopra.

## Il suo posto nella pipeline

Alla fine: dopo le [esposizioni](exposure.md) con maschera, e prima che l'immagine venga codificata per lo schermo o per un file. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF auto-range
bayerz edit photo.ORF set agx.contrast=30 agx.saturation=15
bayerz edit photo.ORF set agx.black=-7 agx.toe=1.8       # ombre più profonde e morbide
bayerz edit photo.ORF set agx.saturation=-100            # bianco e nero
```
