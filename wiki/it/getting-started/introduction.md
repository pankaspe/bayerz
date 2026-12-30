# Introduzione

Cos'è Bayerz, cosa ci puoi fare oggi e cosa manca ancora.

Bayerz è un programma per sviluppare i RAW su Linux: parte dai dati registrati dalla tua fotocamera
e ti aiuta a trasformarli in una foto finita. Il file originale non viene mai modificato. Tutto
quello che cambi finisce in un piccolo file di testo accanto alla foto, il file delle modifiche
(`photo.ORF.bz`).

La finestra (`bayerz darkroom`) è divisa in tre parti:

- **[La Libreria](../library/overview.md)**, dove ritrovi le foto per cartella, data, stelle, filtri
  o gallerie.
- **[Il visualizzatore](../viewer/viewing.md)**, che mostra una foto in grande o più foto
  affiancate.
- **[La camera oscura](../darkroom/window.md)**, dove le sviluppi, con la foto al centro e i moduli
  di lato.

Puoi usarlo anche dalla **riga di comando**: c'è un comando per ogni operazione (`bayerz render`,
`bayerz edit`…), l'opzione `--json` per gli script e un server MCP per gli agenti IA. Finestra e
riga di comando lavorano sullo stesso file delle modifiche, quindi quello che fai da una parte lo
ritrovi dall'altra.

> [!NOTE]
> Bayerz è in pre-alpha. Tutto quello che leggi in queste pagine funziona già, ma i formati e i
> comandi possono ancora cambiare da una versione all'altra. Le fotocamere che abbiamo provato sono
> elencate una per una in [Fotocamere supportate](../file-formats/supported-cameras.md).

## Cosa funziona oggi

- La lettura dei file OM System / Olympus ORF, Panasonic RW2 (da GH1 a GH7, G9 e G9 Mark II, S1,
  S1R, S5), Sony ARW, Canon CR2 e CR3, Nikon NEF e NRW, Pentax PEF, Samsung SRW, Leica RWL, Fujifilm
  RAF (sensori X-Trans e Bayer) e DNG, affidata a un programma separato e isolato dal resto del
  sistema.
- Lo sviluppo sulla scheda grafica (Vulkan), o sul processore se non ce n'è una utilizzabile. Tra le
  due immagini c'è al massimo un livello di differenza su 8 bit.
- I moduli: pixel caldi, ricostruzione delle alte luci, aberrazione cromatica e frange viola,
  riduzione del rumore raw, correzioni dell'obiettivo lette dal file, ritaglio e raddrizzamento,
  bilanciamento del bianco (come scattata, automatico, i preset della fotocamera, temperatura e
  tinta, prelievo dalla foto), nitidezza di acquisizione, esposizione, filtro graduato, vignetta,
  contrasto locale, equalizzatore colore, bianco e nero, color grading, AgX e nitidezza, più il
  ritocco (correggi e clona).
- Le maschere per luminosità, colore, gradiente, ellisse o tracciato, che puoi combinare, rifinire e
  riutilizzare dando loro un nome.
- La cronologia con annulla e ripeti, le istantanee, le varianti, i preset e la copia delle
  modifiche da una foto all'altra.
- La camera oscura: foto in schede, la finestra di apertura file del tuo desktop, zoom, indicatori
  di clipping, prima e dopo, una vista per valutare il colore e tre temi neutri.
- La Libreria: miniature sviluppate da Bayerz, JPEG, PNG, TIFF e WebP accanto ai RAW, confronto tra
  foto affiancate.
- L'esportazione di una foto o di un'intera cartella, da una finestra o in secondo piano, con i
  profili colore di uscita, in JPEG, PNG e TIFF (8 o 16 bit) e in WebP, senza perdita o scegliendo
  la qualità.

## Cosa manca ancora

- Il RAW High Efficiency di Nikon, perché la sua compressione è coperta da brevetti ([i
  dettagli](../file-formats/supported-files.md#nikon-high-efficiency)).
- Altri formati RAW (Hasselblad…).
- La selezione automatica del soggetto o del cielo.
- Windows e macOS, su cui però abbiamo cominciato a lavorare.

## Come leggere queste pagine

Le pagine seguono l'ordine dell'elenco di lato:

1. **Per iniziare**: [Installazione](install.md), poi [La tua prima foto](first-photo.md).
2. **Come funziona Bayerz**: cos'è un file RAW, perché Bayerz lavora sulla [luce della
   scena](../how-it-works/scene-referred.md) e com'è fatta [la
   pipeline](../how-it-works/pipeline.md) che ogni foto attraversa. Se incontri una parola che non
   conosci, cercala nel [Glossario](../how-it-works/glossary.md).
3. **La Libreria**, **Il visualizzatore** e **La camera oscura**, le tre parti del programma. Nel
   capitolo sulla camera oscura trovi anche [dove vengono salvate le
   modifiche](../editing/edits.md), le maschere e [cosa fa ogni modulo](../modules/overview.md).
4. **Diario di studio**: [come nasce Bayerz](../notes/project.md) e cosa impariamo strada facendo.
5. **Formati dei file** e **Aiuto**.
6. **Riga di comando**, in fondo: per modificare una foto non serve mai, ma è comoda per sviluppare
   un'intera cartella in un colpo solo. Se non hai mai usato un terminale, [Come leggere questa
   sezione](../command-line/reading.md) parte da zero.

Sul sito puoi scorrere l'elenco delle pagine anche da tastiera: con `Tab` passi da una voce
all'altra, con `Invio` apri o chiudi una parte, con `→` la apri e con `←` la chiudi. Il primo
collegamento che incontri, **Vai al contenuto**, porta direttamente al testo.
