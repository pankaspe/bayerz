# Bilanciamento del bianco

Rende neutro ciò che era neutro sotto la luce della scena.

**Nella camera oscura:** SVILUPPO (Base) · **Chiave** `white_balance` · il primo c'è sempre · se ne possono aggiungere altri come regolazioni, ognuno con la sua maschera (per luci miste)

## Che cosa fa

Ogni luce ha un colore. Quella di una candela è arancione, l'ombra sotto un cielo azzurro è blu, la lampada di un ufficio può essere verde. I nostri occhi si adattano e vedono lo stesso bianca una camicia bianca; un sensore
no. Il bilanciamento del bianco dice a Bayerz sotto quale luce era la scena, così ciò che era neutro (bianco, grigio) resta neutro, e ogni altro colore si sposta di conseguenza.

## Quando usarlo

- **I colori sembrano troppo caldi o troppo freddi**: scegli la luce per nome, o muovi Temperatura.
- **Nella foto c'è qualcosa di grigio o di bianco**: usa **Preleva una zona neutra** lì sopra. Di solito è il modo più preciso.
- **Due luci in una foto** (una finestra illuminata a tungsteno in una sera blu, il lato in ombra di una strada): aggiungi un secondo bilanciamento del bianco con una maschera. Vedi più sotto.
- **Di proposito**: una luce un po' più calda per un tramonto, una più fredda per la neve. Il bilanciamento del bianco è anche una scelta creativa.

Su un **sensore monocromatico** il bilanciamento del bianco non viene usato: vede quanta luce c'è, non il suo colore. Per dare un tono a una foto così, aggiungi un [Color grading](colour-grading.md).

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Luce (`preset`) | Come scattata, Auto, Luce diurna, Nuvoloso, Ombra, Tungsteno, Fluorescente, Flash, Personalizzato | Come scattata | **Come scattata**: la scelta della fotocamera. **Auto**: trovata dalle parti neutre della foto. Da **Luce diurna** a **Flash**: il preset della fotocamera quando il file ce l'ha, altrimenti una luce standard. **Personalizzato**: la temperatura e la tinta che scegli tu. |
| Temperatura (`temperature`) | da 2000 a 12000 K | 5500 | La temperatura di colore della luce. Più bassa per una luce più calda: la foto diventa più fredda per compensarla. |
| Tinta (`tint`) | da −150 a +150 | 0 | Sopra 0, una luce più verde (la foto va verso il magenta per compensarla); sotto 0, una più magenta. |
| Adattamento (`adaptation`), avanzato | da 0 a 100 % | 100 % | Quanto l'occhio si adatta alla luce. 100 % rende neutro il suo bianco; meno conserva un po' del colore della luce, come fa l'occhio in una stanza dalla luce calda. |

Mentre è scelta una luce per nome, Temperatura e Tinta mostrano quella luce. Muovere una delle due la rende **Personalizzata**, partendo da lì.

**Preleva una zona neutra**: fai clic, o trascina, su qualcosa nella foto che dovrebbe essere grigio o bianco (non un bianco bruciato: non ha più un colore da leggere). La luce viene impostata in modo che sia neutro. `Esc`
rinuncia.

## Con una maschera: due luci

**+ Aggiungi una regolazione con maschera** → Bilanciamento del bianco ne aggiunge un altro, un livello di REGOLAZIONI, che agisce solo dove dice la sua maschera: per esempio il lato in ombra di una strada, scelto dalla sua
luminosità. Imposta la sua luce come quella del primo. Vedi [Maschere](../editing/masks.md).

## Come funziona

Bayerz non si limita a moltiplicare rosso e blu, come fanno gli sviluppatori più vecchi. Ricava il bianco della luce dalla temperatura e dalla tinta (o dalla fotocamera), poi adatta i colori a quel bianco come si adatta l'occhio,
con un modello che si chiama **CAT16**. Il tutto è compreso nel passo che porta i colori della fotocamera nello spazio colore di lavoro di Bayerz, quindi non costa niente in più.

Un bilanciamento del bianco con maschera riadatta la sua parte della foto dalla luce del primo alla propria, nella misura della sua maschera.

## Il suo posto nella pipeline

Il primo bilanciamento del bianco fa parte del colore d'ingresso, subito dopo la [demosaicizzazione](demosaic.md). Quelli con maschera lo seguono, prima della [nitidezza di acquisizione](capture-sharpening.md). Vedi [La
pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set white_balance.preset=cloudy
bayerz edit photo.ORF set white_balance.temperature=4800 white_balance.tint=10
bayerz edit photo.ORF pick-white 0.42 0.61 0.05 0.04   # una zona presa come grigia
bayerz edit photo.ORF mask white_balance:shade add luminance 0 0 30 45 feather 30
bayerz edit photo.ORF set white_balance:shade.preset=shade
```

In `pick-white`, i quattro numeri sono il lato sinistro, quello superiore, la larghezza e l'altezza della zona, come frazioni della foto (da 0 a 1).
