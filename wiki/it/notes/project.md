# Il progetto

Perché esiste Bayerz, come viene fatto, e perché ci sono queste note.

Bayerz è cominciato il 21 novembre 2026 con un fotografo, una OM System OM-1 e un desiderio semplice: i pochi strumenti che portano una foto dalla fotocamera all'immagine finita, senza gli altri cento. Si ispira a darktable, di cui condivide il modo di lavorare
sulla luce della scena.

## Tutto scritto qui

I decodificatori dei RAW, il colore, il codice per la scheda grafica, la finestra, il testo che ci sta dentro e i JPEG che scrive stanno tutti in un solo repository, in un solo linguaggio, Zig, senza nessuna libreria esterna. Costruire così è più lento. Ha due ricompense. Sappiamo che cosa fa ogni parte, e possiamo cambiarle tutte.

Questo fa di Bayerz anche un modo per studiare. Per scrivere un decodificatore devi capire il file, e per scrivere una demosaicizzazione devi capire il sensore. Lo costruiamo per usarlo, e per imparare come è fatta una fotografia.

## Come si sceglie

- **Prima misurare, poi scegliere.** Quando ci sono due modi di fare una cosa, si provano tutti e due su foto vere, con dei numeri. I numeri si conservano, anche quando Bayerz perde.
- **Poi guardare.** Un numero può preferire l'immagine peggiore. L'ultima parola è al 100 % sullo schermo.
- **Confrontarsi con gli altri.** I valori che Bayerz legge da un RAW sono confrontati con quelli di LibRaw, uno per uno. Dove sono diversi cerchiamo il motivo e lo scriviamo.
- **Dire che cosa non funziona.** L'elenco dei bug dice che cosa è ancora aperto. Le pagine di questo wiki dicono che cosa un modulo non sa ancora fare.

## Tre cose

[La Libreria](../library/overview.md) trova le foto, [il visualizzatore](../viewer/viewing.md) le guarda, [la camera oscura](../darkroom/window.md) le sviluppa. Tutto il resto è lì per servire queste tre.

## Queste note

Le pagine di questa parte sono il nostro diario di studio: che cosa abbiamo provato, dove abbiamo sbagliato, che cosa abbiamo capito. Per usare Bayerz non servono. [Che cosa è noto, che cosa è nostro](known-and-ours.md) dice quali idee vengono da altri, [Una demosaicizzazione per X-Trans](x-trans.md) racconta com'è nato un
pezzo, e [Cose che abbiamo imparato](learned.md) raccoglie quelle più piccole.
