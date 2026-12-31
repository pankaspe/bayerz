# Ritaglio

Raddrizza la foto e la ritaglia in un rettangolo, con proporzioni libere o fisse.

**Nella camera oscura:** SVILUPPO, riga **Ritaglio** (Base) · strumenti **C** e **R** nella barra sotto la foto · **Chiave** `crop` · una volta sola · attivo · senza maschera

## Cosa fa

- **Ritaglio** conserva un rettangolo della foto e lascia fuori il resto. Se scegli una forma (3:2,
  1:1…) le proporzioni restano quelle mentre trascini; con Libera puoi muovere ogni lato per conto
  suo.
- **Raddrizza** ruota la foto fino a 45° in un senso o nell'altro, per rimettere in piano un
  orizzonte storto. Il rettangolo resta sempre dentro la foto ruotata, quindi non ti ritrovi mai con
  angoli vuoti.

Puoi sempre tornare indietro. Il file delle modifiche conserva il rettangolo e l'angolo, il RAW non
viene toccato, e **Tutta la foto** (o l'occhio della riga) fa riapparire tutto.

## Sulla foto

Premi **C**, scegli **Ritaglia sulla foto** nella riga o fai clic sull'icona del ritaglio nella
barra sotto la foto. Vedi la foto intera, ruotata secondo l'angolo, con sopra il rettangolo dritto e
il resto attenuato:

- trascina un **lato** o un **angolo** per ridimensionarlo. In quei punti il puntatore diventa una
  freccia, e se hai scelto una forma gli angoli ne rispettano le proporzioni;
- trascina **dentro** il rettangolo per spostarlo;
- usa la griglia per collocare il soggetto. Mostra i **terzi** (o la sezione **aurea**, che scegli
  nella striscia) e diventa più visibile mentre trascini.

La striscia sopra la foto contiene **Formato**, **Inverti** (la stessa forma nell'altro verso),
**Angolo**, la griglia, **Tutta la foto** e **Fatto**. Puoi finire anche con **Invio** o **Esc**, e
vedi la foto ritagliata. Ogni trascinamento è una voce della cronologia.

Con **Raddrizza** (**R**) tracci una linea lungo l'orizzonte, o lungo qualcosa che dovrebbe essere
verticale. Quando la lasci, la foto ruota finché la linea non è in piano (o a piombo), e il ritaglio
diventa il più grande possibile per la sua forma. A quel punto sei di nuovo sul ritaglio, se vuoi
rifinirlo.

## Quando usarlo

- L'orizzonte è storto: premi **R** e traccia una linea che lo segua.
- Ti serve un formato per la stampa o per i social: scegline la forma (4:5 per un post verticale,
  16:9 per uno schermo).
- Vuoi un'inquadratura più stretta: trascina un angolo verso l'interno, poi sposta il rettangolo sul
  soggetto.

## Controlli

| Controllo | Chiave | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- | --- |
| Angolo | `angle` | da −45° a 45° | 0° | Ruota la foto; i valori positivi la ruotano in senso orario |
| Formato | `aspect` | `free`, `original`, `square`, `four_five`, `three_two`, `four_three`, `sixteen_nine` | `original` | Le proporzioni che il rettangolo mantiene |
| X, Y (avanzati) | `x`, `y` | da 0 a 100 % | 50 % | Il centro del rettangolo, in orizzontale e in verticale |
| Larghezza, Altezza (avanzati) | `width`, `height` | da 1 a 100 % | 100 % | I suoi lati, in percentuale di quelli della foto |

Quando cambi l'angolo, il rettangolo viene riadattato dentro la foto ruotata. Se era il più grande
possibile per la sua forma, continua a esserlo. Quando cambi la forma, il rettangolo conserva il
centro e occupa tutto lo spazio che può.

## Come funziona

**La foto viene ricampionata una volta sola.** Rotazione e taglio avvengono nello stesso passaggio
che corregge l'[obiettivo](lens.md) e porta la foto alla dimensione dello schermo, quindi ogni pixel
del risultato viene letto una sola volta dall'immagine demosaicizzata. Se non ruoti la foto, il
ritaglio ha esattamente gli stessi pixel di quella intera. Sulla scheda grafica il costo è troppo
piccolo per misurarlo (l'intero passaggio richiede qualche millisecondo su una foto da 20 MP), e un
ritaglio più piccolo lascia meno da sviluppare.

**Le maschere non si spostano quando ritagli.** Maschere, linee dei filtri graduati e contagocce
appartengono alla foto intera, quindi restano dove sono anche se tagli o raddrizzi. La
[vignetta](vignette.md) fa eccezione: segue la foto ritagliata, in modo da incorniciare quello che
hai tenuto. **Gamma automatica** di AgX legge solo la parte che hai tenuto.

## Il suo posto nella pipeline

Subito dopo l'[obiettivo](lens.md), nello stesso passaggio, e prima del [bilanciamento del
bianco](white-balance.md). Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```sh
bayerz edit photo.orf set crop.angle=-1.5
bayerz edit photo.orf set crop.width=80 crop.height=80 crop.x=45
bayerz render photo.orf -o photo.jpg --set crop.enabled=false   # tutta la foto, solo questa volta
```
