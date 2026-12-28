# Ritocco

Copre piccole cose (polvere sul sensore, un rametto, una scia nel cielo) con l'immagine lì vicino.

**Nella camera oscura:** SVILUPPO, riga **Ritocco** (Raw) · strumento **Q** nella barra sotto la foto · **Chiave** `retouch` · una volta sola · spento finché non aggiungi un punto · senza maschera

## Che cosa fa

Ogni **punto** è una forma (un cerchio, o una linea disegnata intorno a qualcosa di più lungo) e una **sorgente**, una parte della foto lì vicino con la stessa forma. Il punto viene coperto con la sorgente:

- **Correggi** (la scelta iniziale) prende la texture della sorgente (la sua grana, il suo dettaglio fine) e le dà la luce e il colore che ci sono subito intorno al punto. Non si vede nessun bordo, anche quando la sorgente è un po' più
  chiara o più scura del punto.
- **Clona** copia la sorgente così com'è: per un punto con intorno molte cose diverse, dove Correggi ne trascinerebbe dentro i colori.

I punti sono collocati sull'immagine della fotocamera, prima che l'obiettivo sia corretto, la foto ritagliata o raddrizzata: la polvere sul sensore sta nello stesso posto in ogni foto di una sessione, così un punto copiato con le modifiche
su un'altra foto cade sullo stesso granello. Non si butta via niente: il file delle modifiche conserva i punti, il RAW non viene toccato, e l'occhio della riga mostra la foto senza.

## Sulla foto

Premi **Q**, o **Ritocca sulla foto** nella riga, o l'icona del ritocco nella barra sotto la foto. Ogni punto è disegnato con un contorno continuo, la sua sorgente tratteggiata, e una linea tra i due:

- **fai clic** su qualcosa di piccolo: lì nasce un cerchio; la sorgente viene trovata nelle vicinanze, dove la foto intorno le somiglia di più (nel frattempo nella riga si legge «Cerco una toppa…»);
- **trascina intorno** a qualcosa di più lungo (la scia di un aereo, un cavo): la linea diventa una forma chiusa;
- **trascina un punto** per spostarlo (la sua sorgente resta dov'era), **trascina la sorgente tratteggiata** per scegliere un altro posto;
- la **rotella** sopra un punto lo ingrandisce o lo rimpicciolisce (il prossimo cerchio prende quella dimensione);
- **Canc** toglie il punto scelto.

Una striscia sopra la foto contiene **Correggi / Clona**, la **Sfumatura** e l'**Opacità** del punto scelto, e **Fatto**. Anche **Invio** o **Esc** terminano. Ogni punto aggiunto, spostato o cambiato è una voce della cronologia («Punto 3»).

La riga elenca tutti i punti (**Punto 1 · Cerchio · Correggi**): un clic ne sceglie uno, la sua × lo toglie; lì ci sono anche il riempimento, la sfumatura e l'opacità di quello scelto.

## Quando usarlo

- Polvere del sensore in un cielo: ingrandisci al 100 % e fai clic su ogni granello.
- La scia di un aereo, un cavo elettrico: un solo trascinamento intorno, un po' più largo.
- Un punto su uno sfondo pieno di dettagli (foglie, sassi): **Clona**, poi trascina la sorgente su una parte che continua il disegno.

## Controlli

| Controllo | A parole | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- | --- |
| Riempimento | `heal`, `clone` | | `heal` | Come la sorgente copre il punto |
| Sfumatura | `soft S` | da 0 a 10 % del lato lungo | 0,2 % | Fin dove, oltre il contorno, la toppa svanisce |
| Opacità | `opacity O` | da 0 a 1 | 1 | Quanto della toppa si conserva |

Dalla riga di comando i punti si aggiungono e si tolgono con `bayerz edit FILE retouch add SPOT` e `retouch remove N` (vedi [edit](../command-line/edit.md)); `bayerz get` li elenca.

## Come funziona

Un punto lavora sull'immagine subito dopo la demosaicizzazione: luce lineare, bilanciata, come l'ha vista il sensore. **Clona** copia la sorgente pixel per pixel. **Correggi** misura, su un anello di punti appena fuori, quanto ciò che circonda
il punto differisce da ciò che circonda la sorgente (in stop, per ogni colore), distribuisce quella differenza dolcemente all'interno (una membrana che passa per l'anello, con le coordinate del valor medio: ogni pixel è calcolato per conto suo, allo
stesso modo sulla scheda grafica e sul processore) e la aggiunge alla sorgente. I punti lavorano in ordine, ognuno su ciò che hanno lasciato quelli prima. Una sorgente non indicata viene scelta tra vari posti intorno al punto: quella il cui anello
somiglia di più al suo. Sulla scheda grafica un punto costa molto meno di un millisecondo a 20 MP.
