# Cronologia e istantanee

Annullare e ripetere, tornare a una qualsiasi modifica, e le istantanee: punti delle modifiche che conservi.

## La cronologia

Ogni modifica è una voce della cronologia: l'esposizione a +0,70 EV, la luce del bilanciamento del bianco su Luce diurna, l'esposizione tornata ai valori
predefiniti. Nella camera oscura la scheda **Cronologia** della barra laterale le elenca a parole, la più recente in cima, giù fino alla foto senza modifiche.

- `Ctrl+Z` annulla l'ultima modifica; `Ctrl+Maiusc+Z` o `Ctrl+Y` la ripete.
- Un clic su una modifica torna a quella, o di nuovo avanti. La prossima modifica che fai elimina ciò che veniva dopo.
- Il puntatore fermo su una modifica mostra la foto com'era in quel punto, con il suo nome sopra, prima di andarci: passa da una riga all'altra per confrontare,
  e allontanati per riavere le tue modifiche. Non cambia niente. Lo stesso vale per un'istantanea, per un'altra variante, e per la riga su cui sono i tasti (`↑`
  `↓`). Con il prima e dopo in vista, quel punto prende il posto del «prima». Il ritaglio resta quello delle tue modifiche attuali, e così l'istogramma.

Dalla riga di comando:

```console
bayerz edit photo.ORF undo        # l'ultima modifica
bayerz edit photo.ORF undo 3      # le ultime tre
bayerz edit photo.ORF redo
```

## Istantanee

Un'istantanea è un punto della cronologia fissato, con un nome se vuoi. Conserva le modifiche com'erano lì, qualunque cosa diventi la cronologia: se annulli e cambi
strada quel punto sparisce, l'istantanea resta. Una variante ne contiene fino a 16.

Nella camera oscura, fai clic destro su una modifica e scegli **Fissa come istantanea**. Le istantanee sono elencate nella scheda Cronologia; clic destro su una per
rinominarla, toglierla, confrontarla con la foto, o cominciare da lei una nuova variante.

```console
bayerz snapshot photo.ORF pin                 # le modifiche come sono ora
bayerz snapshot photo.ORF pin 2               # com'erano dopo 2 modifiche
bayerz snapshot photo.ORF rename 1 "first look"
bayerz snapshot photo.ORF
 1  "first look", step 2, after white_balance.preset=cloudy  (2 instances)
bayerz snapshot photo.ORF variant 1 natural   # una variante dall'istantanea 1
```

## Che cosa mostra il «prima»

Il prima e dopo (`\`, `Y`) confronta la foto con qualcosa. L'elenco **Prima** della scheda Cronologia sceglie con che cosa: la foto senza modifiche (la scelta
iniziale), una delle istantanee, o un'altra [variante](variants.md). La scelta dura finché la foto è aperta; non viene salvata.
