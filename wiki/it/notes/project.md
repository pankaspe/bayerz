# Il progetto

Perché esiste Bayerz, come lo facciamo e a cosa servono queste note.

Bayerz è nato il 21 novembre 2026 da un fotografo e da una OM System OM-1. Il desiderio era
semplice: avere i pochi strumenti che portano una foto dalla fotocamera all'immagine finita, senza
cento altri intorno. Si ispira a darktable, e come darktable lavora sulla luce della scena.

## Tutto scritto qui

I decodificatori dei RAW, il colore, il codice per la scheda grafica, la finestra con i suoi testi e
i JPEG che scrive stanno tutti in un solo repository, in un solo linguaggio, Zig, senza librerie
esterne. Costruire un programma così richiede più tempo, ma sappiamo cosa fa ogni parte e possiamo
cambiarle tutte.

Per noi è anche un modo di studiare. Non puoi scrivere un decodificatore senza capire il file, né
una demosaicizzazione senza capire il sensore. Costruiamo Bayerz per usarlo, e per imparare come
nasce una fotografia.

## Come decidiamo

- **Prima misuriamo.** Quando ci sono due modi di fare una cosa, li proviamo entrambi su foto reali
  e annotiamo i numeri, anche quando Bayerz perde.
- **Poi guardiamo.** A volte i numeri preferiscono l'immagine peggiore, quindi la decisione finale
  la prendiamo a occhio, con la foto al 100 % sullo schermo.
- **Ci confrontiamo con gli altri.** Controlliamo i valori che Bayerz legge da un RAW con quelli di
  LibRaw, uno per uno. Dove sono diversi, cerchiamo il motivo e lo scriviamo.
- **Diciamo cosa non funziona.** L'elenco dei bug raccoglie quelli ancora aperti, e le pagine di
  questo wiki spiegano cosa un modulo non sa ancora fare.

## Le tre parti di Bayerz

Nella [Libreria](../library/overview.md) trovi le tue foto, nel
[visualizzatore](../viewer/viewing.md) le guardi e nella [camera oscura](../darkroom/window.md) le
sviluppi. Tutto il resto di Bayerz è al servizio di queste tre.

## Queste note

Questa parte della wiki è il nostro diario di studio: cosa abbiamo provato, dove abbiamo sbagliato e
cosa abbiamo capito. Per usare Bayerz non ti serve. [Cosa è noto, cosa è nostro](known-and-ours.md)
spiega quali idee vengono da altri, [Una demosaicizzazione per X-Trans](x-trans.md) racconta com'è
nata una delle parti, e [Cose che abbiamo imparato](learned.md) raccoglie le storie più brevi.
