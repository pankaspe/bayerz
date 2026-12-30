# Bilanciamento del bianco

Toglie la dominante di colore della luce, così i bianchi e i grigi appaiono neutri.

**Nella camera oscura:** SVILUPPO (Base) · **Chiave** `white_balance` · il primo c'è sempre · se ne possono aggiungere altri come regolazioni, ognuno con la sua maschera (per luci miste)

## Cosa fa

Ogni luce ha un colore. Quella di una candela è arancione, l'ombra sotto un cielo sereno è blu, la
lampada di un ufficio può tendere al verde. I nostri occhi si adattano e continuano a vedere bianca
una camicia bianca, mentre un sensore no. Con il bilanciamento del bianco dici a Bayerz in che luce
si trovava la scena, e lui riporta neutri i bianchi e i grigi, spostando di conseguenza tutti gli
altri colori.

## Quando usarlo

- **I colori sembrano troppo caldi o troppo freddi.** Scegli la luce per nome, o muovi Temperatura.
- **Nella foto c'è qualcosa di grigio o di bianco.** Usa **Preleva una zona neutra** in quel punto:
  di solito è il metodo più preciso.
- **Nella foto ci sono due luci diverse**, come una finestra illuminata al tungsteno in una sera
  blu, o una strada per metà in ombra. Aggiungi un secondo bilanciamento del bianco con una
  maschera, come spiegato più sotto.
- **Cerchi un'atmosfera**: un po' più calda per un tramonto, più fredda per la neve. Il
  bilanciamento del bianco può essere anche una scelta creativa.

Per le foto di un **sensore monocromatico** il bilanciamento del bianco non c'è, perché il sensore
registra quanta luce arriva ma non il suo colore. Se vuoi dare loro un tono, aggiungi [Color
grading](colour-grading.md).

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Luce (`preset`) | Come scattata, Auto, Luce diurna, Nuvoloso, Ombra, Tungsteno, Fluorescente, Flash, Personalizzato | Come scattata | **Come scattata**: la scelta della fotocamera. **Auto**: ricavata dalle parti neutre della foto. Da **Luce diurna** a **Flash**: il preset della fotocamera quando il file ce l'ha, altrimenti una luce standard. **Personalizzato**: la temperatura e la tinta che scegli tu. |
| Temperatura (`temperature`) | da 2000 a 12000 K | 5500 | La temperatura di colore della luce. Più bassa per una luce più calda: la foto diventa più fredda per compensarla. |
| Tinta (`tint`) | da −150 a +150 | 0 | Sopra 0, una luce più verde (la foto va verso il magenta per compensarla); sotto 0, una più magenta. |
| Adattamento (`adaptation`), avanzato | da 0 a 100 % | 100 % | Quanto l'occhio si adatta alla luce. Al 100 % il bianco diventa neutro; con valori più bassi resta un po' del colore della luce, come succede all'occhio in una stanza con luce calda. |

Quando scegli una luce per nome, Temperatura e Tinta ne mostrano i valori. Se muovi uno dei due
cursori, la luce diventa **Personalizzata**, a partire da lì.

Con **Preleva una zona neutra** fai clic, o trascini, su qualcosa che dovrebbe essere grigio o
bianco, e Bayerz regola la luce per renderlo neutro. Evita i bianchi bruciati, in cui non c'è più un
colore da leggere. Con `Esc` rinunci.

## Con una maschera: due luci

**+ Aggiungi una regolazione con maschera** → Bilanciamento del bianco ne aggiunge un altro come
livello di REGOLAZIONI. Agisce solo dentro la sua maschera, per esempio sul lato in ombra di una
strada selezionato per luminosità, e la sua luce si imposta come quella del primo. Vedi
[Maschere](../editing/masks.md).

## Come funziona

I programmi più vecchi si limitano a moltiplicare il rosso e il blu. Bayerz ricava il bianco della
luce dalla temperatura e dalla tinta (o dalla fotocamera), poi adatta i colori come farebbero i
nostri occhi, con un modello chiamato **CAT16**. Tutto questo fa parte del passaggio che converte i
colori della fotocamera nello spazio colore di lavoro di Bayerz, quindi non richiede tempo in più.

Un bilanciamento del bianco con maschera porta la sua parte della foto dalla luce del primo alla
propria, in proporzione alla maschera.

## Il suo posto nella pipeline

Il primo bilanciamento del bianco fa parte del colore iniziale, subito dopo la
[demosaicizzazione](demosaic.md). Seguono quelli con maschera, prima della [nitidezza di
acquisizione](capture-sharpening.md). Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set white_balance.preset=cloudy
bayerz edit photo.ORF set white_balance.temperature=4800 white_balance.tint=10
bayerz edit photo.ORF pick-white 0.42 0.61 0.05 0.04   # una zona presa come grigia
bayerz edit photo.ORF mask white_balance:shade add luminance 0 0 30 45 feather 30
bayerz edit photo.ORF set white_balance:shade.preset=shade
```

In `pick-white` i quattro numeri indicano il lato sinistro, il lato superiore, la larghezza e
l'altezza della zona, come frazioni della foto (da 0 a 1).
