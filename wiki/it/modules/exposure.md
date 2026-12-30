# Esposizione

Rende la foto più chiara o più scura, in stop, come avrebbe fatto l'esposizione della fotocamera.

**Nella camera oscura:** SVILUPPO (Base) · **Chiave** `exposure` · la prima c'è sempre · se ne possono aggiungere altre come regolazioni, ognuna con la sua maschera

## Cosa fa

L'esposizione moltiplica la luce di tutta l'immagine. **+1 EV** la raddoppia, come uno stop in più
al momento dello scatto, e **−1 EV** la dimezza. Poiché lavora sulla luce della scena, prima che AgX
formi l'immagine, puoi schiarire una foto senza bruciare le alte luci: ci pensa AgX a portarle
gradualmente verso il bianco. Vedi [La luce della scena](../how-it-works/scene-referred.md).

## Quando usarla

- **Quasi sempre, e prima di tutto.** Decidi quanto deve essere luminoso il soggetto, che sia un
  viso o i toni medi di un paesaggio. Quanta luce conservare agli estremi, invece, si sceglie in
  AgX.
- **Quando hai sottoesposto di proposito** per proteggere le alte luci. Da qui riporti la foto alla
  giusta luminosità, con il dettaglio che il sensore ha registrato nelle ombre.
- **Per schiarire e scurire zone precise**, come si faceva in camera oscura. Aggiungi altre
  esposizioni, ognuna con la sua maschera. Vedi più sotto.

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Esposizione (`ev`) | da −10 a +10 EV | quella della fotocamera per la prima; 0 per le altre | +1 raddoppia la luce, −1 la dimezza. |

La prima esposizione appartiene alla foto. C'è sempre, senza interruttore e senza maschera, e il suo
cursore parte dall'**esposizione della fotocamera**, cioè da quanto il produttore schiarisce ogni
foto (+0,37 EV per la OM-1, letti dal file). Per questo una foto della OM-1 non ancora modificata
mostra +0,37, e **↺** riporta a quel valore. `ev=1` significa sempre la foto a +1 EV, con qualsiasi
fotocamera.

## Con una maschera: esposizione locale

**+ Aggiungi una regolazione con maschera** → Esposizione aggiunge un'altra esposizione come livello
di REGOLAZIONI. Agisce solo dentro la sua maschera, e i suoi stop si sommano a quelli della prima.
Scegli da dove partire (Tutta la foto, Ombre, Toni medi, Alte luci, Cielo), imposta gli stop e poi
rifinisci la maschera. È così che si scurisce un cielo troppo chiaro, si schiarisce un viso in ombra
o si scurisce un angolo. Vedi [Maschere](../editing/masks.md).

## Come funziona

L'esposizione è una sola moltiplicazione della luce. La prima non richiede tempo in più, perché fa
parte del passaggio del colore che la precede. Un'esposizione con maschera moltiplica ogni pixel per
i suoi stop, in proporzione alla maschera.

Le maschere leggono la luce com'è **prima** delle esposizioni aggiunte. Per questo, se schiarisci il
cielo, la sua maschera continua a selezionare gli stessi pixel, e due esposizioni con maschera non
interferiscono mai tra loro.

## Il suo posto nella pipeline

Dopo la [nitidezza di acquisizione](capture-sharpening.md) e prima del [Contrasto
locale](local-contrast.md), dei moduli del colore e di [AgX](agx.md). La prima esposizione viene
applicata in anticipo, insieme al colore iniziale. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set exposure.ev=0.5
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100
bayerz edit photo.ORF set exposure:sky.ev=-1
```

`bayerz get` mostra il valore della fotocamera finché non modifichi la prima esposizione. Il resto è
in [edit](../command-line/edit.md).
