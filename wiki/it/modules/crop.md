# Ritaglio

Raddrizza la foto e la taglia in un rettangolo, libero o di una forma fissa.

**Nella camera oscura:** SVILUPPO, riga **Ritaglio** (Base) · strumenti **C** e **R** nella barra sotto la foto · **Chiave** `crop` · una volta sola · attivo · senza maschera

## Che cosa fa

- **Ritaglio**: tiene un rettangolo della foto e lascia fuori il resto. Una forma (3:2, 1:1…) mantiene le proporzioni del rettangolo mentre trascini; Libera lascia andare ogni lato per conto suo.
- **Raddrizza**: gira la foto fino a 45° in un verso o nell'altro, così un orizzonte storto torna in piano. Il rettangolo tenuto è sempre dentro la foto girata: nel risultato non arrivano mai angoli vuoti.

Non si butta via niente: il file delle modifiche conserva il rettangolo e l'angolo, il RAW non viene toccato, e **Tutta la foto** (o l'occhio della riga) riporta tutto.

## Sulla foto

Premi **C**, o **Ritaglia sulla foto** nella riga, o l'icona del ritaglio nella barra sotto la foto. La foto si vede tutta, girata dell'angolo, con sopra il rettangolo tenuto dritto e il resto attenuato:

- trascina un **lato** o un **angolo** per tagliare; con una forma, un angolo la mantiene (lì sopra il puntatore diventa una freccia);
- trascina **dentro** il rettangolo per spostarlo;
- una griglia dei **terzi** (o della sezione **aurea**, si sceglie nella striscia) aiuta a collocare il soggetto: tenue mentre lo strumento è attivo, più chiara mentre trascini.

Una striscia sopra la foto contiene **Forma**, **Gira** (la stessa forma nell'altro verso), **Angolo**, la griglia, **Tutta la foto** e **Fatto**. Anche **Invio** o **Esc** terminano, e la foto si vede ritagliata. Ogni
trascinamento è una voce della cronologia.

**Raddrizza** (**R**): traccia una linea lungo l'orizzonte, o lungo qualcosa che dovrebbe stare dritto in piedi. Lascia, e la foto gira finché la linea non è in piano (o a piombo), con il ritaglio più grande che la
sua forma permette; torni sul ritaglio, per rifinirlo.

## Quando usarlo

- Un orizzonte storto: **R**, e una linea lungo l'orizzonte.
- Una stampa o un formato per i social: scegli la sua forma (4:5 per un post verticale, 16:9 per uno schermo).
- Un'inquadratura più stretta: trascina un angolo verso l'interno, poi sposta il rettangolo sul soggetto.

## Controlli

| Controllo | Chiave | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- | --- |
| Angolo | `angle` | da −45° a 45° | 0° | Gira la foto; un valore positivo la gira in senso orario |
| Forma | `aspect` | `free`, `original`, `square`, `four_five`, `three_two`, `four_three`, `sixteen_nine` | `original` | Le proporzioni che il rettangolo mantiene |
| X, Y (avanzati) | `x`, `y` | da 0 a 100 % | 50 % | Il centro del rettangolo, in orizzontale e in verticale |
| Larghezza, Altezza (avanzati) | `width`, `height` | da 1 a 100 % | 100 % | I suoi lati, come parti di quelli della foto |

Cambiando l'angolo il rettangolo viene riadattato dentro la foto girata; se era il più grande possibile per la sua forma, resta tale. Una nuova forma mantiene il centro e riempie quanto può.

## Come funziona

**Un solo ricampionamento.** La foto viene girata e tagliata nel passo che già annulla i difetti dell'[obiettivo](lens.md) e la porta alla dimensione dello schermo: ogni pixel del risultato viene letto una volta sola
dall'immagine demosaicizzata, nel punto in cui la rotazione e l'obiettivo l'hanno messo. Senza rotazione, il ritaglio tiene esattamente gli stessi pixel della foto intera. Sulla scheda grafica non costa niente di
misurabile (qualche millisecondo per tutto il passo su una foto da 20 MP), e più il ritaglio è piccolo, meno c'è da sviluppare.

**Che cosa resta al suo posto.** Maschere, linee dei filtri graduati e contagocce appartengono alla foto intera, prima di ogni ritaglio: tagliare o raddrizzare non li sposta mai. La [vignetta](vignette.md) è l'eccezione:
sta sulla foto ritagliata, quindi incornicia ciò che hai tenuto. La **Gamma automatica** di AgX legge solo la parte tenuta.

## Il suo posto nella pipeline

Subito dopo l'[obiettivo](lens.md), nello stesso passo, prima del [bilanciamento del bianco](white-balance.md). Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```sh
bayerz edit photo.orf set crop.angle=-1.5
bayerz edit photo.orf set crop.width=80 crop.height=80 crop.x=45
bayerz render photo.orf -o photo.jpg --set crop.enabled=false   # tutta la foto, solo questa volta
```
