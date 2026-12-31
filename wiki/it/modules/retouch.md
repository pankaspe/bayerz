# Ritocco

Copre le piccole cose che non vuoi nella foto, come la polvere sul sensore, un rametto o una scia
nel cielo, usando l'immagine lì vicino.

**Nella camera oscura:** SVILUPPO, riga **Ritocco** (Raw) · strumento **Q** nella barra sotto la foto · **Chiave** `retouch` · una volta sola · spento finché non aggiungi un punto · senza maschera

## Cosa fa

Si lavora con dei **punti**. Ognuno ha una forma (un cerchio, o un contorno disegnato intorno a
qualcosa di più lungo) e un'**area copiata**, cioè una parte della foto lì vicino con la stessa forma.
Ci sono due modi per coprire il punto con l'area copiata:

- **Correggi** (quello predefinito) prende la texture dell'area copiata, con la sua grana e i suoi
  dettagli fini, e le dà la luce e il colore che ci sono intorno al punto. I bordi non si vedono,
  nemmeno se l'area copiata è un po' più chiara o più scura.
- **Clona** riproduce l'area copiata così com'è. Usalo dove lo sfondo è ricco di dettagli, perché lì
  Correggi trascinerebbe nel punto i colori circostanti.

I punti si trovano sull'immagine così come l'ha ripresa la fotocamera, prima della correzione
dell'obiettivo, del ritaglio e della rotazione. La polvere sul sensore è nello stesso posto in tutte
le foto di una sessione, quindi se copi le modifiche su un'altra foto il punto cade sullo stesso
granello. Non perdi nulla: i punti sono nel file delle modifiche, il RAW non viene toccato, e
l'occhio della riga mostra la foto senza.

## Sulla foto

Premi **Q**, scegli **Ritocca sulla foto** nella riga o fai clic sull'icona del ritocco nella barra
sotto la foto. Ogni punto ha un contorno continuo e la sua area copiata uno tratteggiato, uniti da una
linea:

- **fai clic** su qualcosa di piccolo per metterci un cerchio. Bayerz cerca nei dintorni l'area
  più adatta, quella con intorno la foto più simile (nel frattempo la riga dice «Ricerca di un'area da copiare…»);
- **trascina intorno** a qualcosa di più lungo, come la scia di un aereo o un cavo, e la linea
  diventa una forma chiusa;
- **trascina un punto** per spostarlo lasciando ferma l'area copiata, o **trascina l'area
  copiata**, quella tratteggiata, per sceglierne un'altra;
- gira la **rotella** sopra un punto per ingrandirlo o rimpicciolirlo (il prossimo cerchio avrà la
  stessa dimensione);
- premi **Canc** per eliminare il punto scelto.

La striscia sopra la foto contiene **Correggi / Clona**, la **Sfumatura** e l'**Opacità** del punto
scelto, e **Fatto**. Puoi finire anche con **Invio** o **Esc**. Ogni punto aggiunto, spostato o
cambiato è una voce della cronologia («Punto 3»).

Nella barra laterale la riga elenca tutti i punti (**Punto 1 · Cerchio · Correggi**). Con un clic ne
scegli uno, con la sua × lo elimini; lì trovi anche il riempimento, la sfumatura e l'opacità di
quello scelto.

## Quando usarlo

- C'è della polvere del sensore in un cielo: ingrandisci al 100 % e fai clic su ogni granello.
- C'è la scia di un aereo o un cavo elettrico: trascina una volta intorno, tenendoti un po' largo.
- Il punto è su uno sfondo ricco di dettagli (foglie, sassi): usa **Clona**, poi trascina l'area
  copiata su una parte che continua il disegno.

## Controlli

| Controllo | Nel testo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- | --- |
| Riempimento | `heal`, `clone` | | `heal` | In che modo l'area copiata copre il punto |
| Sfumatura | `soft S` | da 0 a 10 % del lato lungo | 0,2 % | Fin dove l'area copiata sfuma oltre il contorno |
| Opacità | `opacity O` | da 0 a 1 | 1 | Quanto si vede dell'area copiata |

Dalla riga di comando aggiungi e togli i punti con `bayerz edit FILE retouch add SPOT` e `retouch
remove N` (vedi [edit](../command-line/edit.md)), e `bayerz get` li elenca.

## Come funziona

Il ritocco avviene subito dopo la demosaicizzazione, sulla luce lineare e con il bianco già
bilanciato. **Clona** riproduce l'area copiata pixel per pixel. **Correggi** considera un anello di punti
appena fuori dal contorno e misura quanto i dintorni del punto sono diversi da quelli dell'area copiata
(in stop, per ogni colore). Poi distribuisce gradualmente questa differenza all'interno del punto e
la somma all'area copiata. Tecnicamente è una membrana che passa per l'anello, con le coordinate del
valor medio: ogni pixel si calcola indipendentemente dagli altri, con lo stesso risultato sulla
scheda grafica e sul processore.

I punti vengono applicati in ordine, ognuno sul risultato dei precedenti. Se non scegli
un'area da copiare, Bayerz prova diversi posti intorno al punto e prende quello con l'anello più simile. Sulla
scheda grafica un punto richiede molto meno di un millisecondo a 20 MP.
