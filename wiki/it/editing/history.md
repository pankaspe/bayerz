# Cronologia e istantanee

Annulla e ripeti, torna a qualsiasi punto del lavoro e conserva come istantanee i punti che contano.

## La cronologia

La cronologia ha una voce per ogni modifica che fai, per esempio l'esposizione portata a +0,70 EV,
la luce del bilanciamento del bianco cambiata in Luce diurna, o l'esposizione riportata ai valori
predefiniti. Nella camera oscura la trovi nella scheda **Cronologia** della barra laterale, con la
modifica più recente in cima e la foto senza modifiche in fondo.

- `Ctrl+Z` annulla l'ultima modifica, `Ctrl+Maiusc+Z` o `Ctrl+Y` la ripete.
- Fai clic su una modifica per tornare a quel punto, o per andare di nuovo avanti. Se poi fai una
  nuova modifica, tutto quello che veniva dopo viene eliminato.
- Ferma il puntatore su una modifica per vedere la foto com'era allora, con il nome della modifica
  sopra. Puoi passare da una riga all'altra per confrontare, e quando ti allontani tornano le tue
  modifiche. Non cambia nulla. Funziona anche con le istantanee, con le altre varianti e con la riga
  che raggiungi da tastiera (`↑` `↓`). Se stai guardando il prima e dopo, quel punto prende il posto
  del «prima». Il ritaglio e l'istogramma restano quelli delle modifiche attuali.

Dalla riga di comando:

```console
bayerz edit photo.ORF undo        # l'ultima modifica
bayerz edit photo.ORF undo 3      # le ultime tre
bayerz edit photo.ORF redo
```

## Istantanee

Un'istantanea fissa un punto della cronologia, con un nome se vuoi. Se annulli e prendi un'altra
strada, quel punto sparisce dalla cronologia, ma l'istantanea conserva le modifiche com'erano. Ogni
variante può contenerne fino a 16.

Nella camera oscura fai clic destro su una modifica e scegli **Salva come istantanea**. Le
istantanee sono elencate nella scheda Cronologia, dove con un clic destro puoi rinominarle,
toglierle, confrontarle con la foto o usarle per iniziare una nuova variante.

```console
bayerz snapshot photo.ORF pin                 # le modifiche come sono ora
bayerz snapshot photo.ORF pin 2               # com'erano dopo 2 modifiche
bayerz snapshot photo.ORF rename 1 "first look"
bayerz snapshot photo.ORF
 1  "first look", step 2, after white_balance.preset=cloudy  (2 instances)
bayerz snapshot photo.ORF variant 1 natural   # una variante dall'istantanea 1
```

## Cosa mostra il «prima»

Il prima e dopo (`\`, `Y`) confronta la foto attuale con un punto che scegli dall'elenco **Prima**
della scheda Cronologia. Può essere la foto senza modifiche (la scelta predefinita), una delle
istantanee o un'altra [variante](variants.md). La scelta vale finché la foto è aperta, e non viene
salvata.
