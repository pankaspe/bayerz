# Esposizione

Schiarisce o scurisce la luce, in stop, come avrebbe fatto l'esposizione della fotocamera.

**Nella camera oscura:** SVILUPPO (Base) · **Chiave** `exposure` · la prima c'è sempre · se ne possono aggiungere altre come regolazioni, ognuna con la sua maschera

## Che cosa fa

L'esposizione moltiplica la luce di tutta l'immagine. **+1 EV** la raddoppia, come uno stop in più nella fotocamera; **−1 EV** la dimezza. Siccome lavora sulla luce della scena, prima che AgX formi l'immagine, un'esposizione più
chiara non taglia le alte luci in un bianco piatto: AgX le fa arrivare al bianco dolcemente. Vedi [La luce della scena](../how-it-works/scene-referred.md).

## Quando usarla

- **Per prima, quasi sempre.** Stabilisci quanto deve essere chiaro il tuo soggetto: un viso, i toni medi di un paesaggio. Usa l'esposizione per quello, e AgX per quanta della luce più chiara e più scura si conserva.
- **Una foto esposta per proteggere le alte luci** (più scura di proposito) torna su da qui, con il dettaglio nelle ombre che il sensore ha registrato.
- **Schiarire e bruciare**, come in camera oscura: altre esposizioni, ognuna con una maschera, schiariscono o scuriscono parti della foto. Vedi più sotto.

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Esposizione (`ev`) | da −10 a +10 EV | quella della fotocamera per la prima; 0 per le altre | +1 raddoppia la luce, −1 la dimezza. |

La prima esposizione è quella propria della foto. C'è sempre, senza interruttore e senza maschera. Il suo cursore parte dall'**esposizione della fotocamera**: la schiarita che chi l'ha costruita dà a ogni foto (+0,37 EV per la OM-1,
letta dal file). Così una foto OM-1 senza modifiche mostra +0,37, e **↺** la riporta lì. `ev=1` significa sempre la foto a +1 EV, qualunque sia la fotocamera.

## Con una maschera: esposizione locale

**+ Aggiungi una regolazione con maschera** → Esposizione ne aggiunge un'altra, un livello di REGOLAZIONI, che agisce solo dove dice la sua maschera. Ognuna somma i suoi stop alla prima. Scegli da dove parte la maschera (Tutta la
foto, Ombre, Toni medi, Alte luci, Cielo), imposta gli stop, e rifinisci la maschera. È così che si scurisce un cielo chiaro, si schiarisce un viso in ombra o si brucia un angolo. Vedi [Maschere](../editing/masks.md).

## Come funziona

L'esposizione è una sola moltiplicazione della luce. La prima non costa proprio niente: è compresa nel passo del colore che viene subito prima. Un'esposizione con maschera moltiplica ogni pixel per i suoi stop, nella misura della maschera,
da per niente a del tutto.

Le maschere leggono la luce **prima** di ogni esposizione aggiunta. Quindi schiarire il cielo non cambia quali pixel prende la maschera del cielo, e due esposizioni con maschera non si disturbano mai.

## Il suo posto nella pipeline

Dopo la [nitidezza di acquisizione](capture-sharpening.md), prima del [Contrasto locale](local-contrast.md), dei moduli del colore e di [AgX](agx.md). La prima esposizione viene applicata prima, insieme al colore d'ingresso. Vedi [La
pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set exposure.ev=0.5
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100
bayerz edit photo.ORF set exposure:sky.ev=-1
```

`bayerz get` mostra il valore della fotocamera finché non tocchi la prima esposizione. Di più in [edit](../command-line/edit.md).
