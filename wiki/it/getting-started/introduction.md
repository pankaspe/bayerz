# Introduzione

Che cos'è Bayerz, che cosa sa fare oggi e che cosa non sa ancora fare.

Bayerz è un programma per sviluppare i RAW su Linux: trasforma i dati registrati dalla tua
fotocamera in una foto finita. Non è distruttivo: il file originale non viene mai scritto, e le tue
modifiche stanno in un piccolo file di testo accanto, il file delle modifiche (`photo.ORF.bz`).

La sua finestra (`bayerz darkroom`) fa tre cose:

- **[La Libreria](../library/overview.md)** trova le tue foto: cartelle, date, stelle, filtri,
  gallerie.
- **[Il visualizzatore](../viewer/viewing.md)** ne mostra una in grande, o diverse affiancate.
- **[La camera oscura](../darkroom/window.md)** le sviluppa, con la foto al centro e i moduli di
  lato.

C'è anche una **riga di comando**, un comando per ogni compito (`bayerz render`, `bayerz edit`…),
con `--json` per gli script e un server MCP per gli agenti IA. Una modifica fatta da una parte si
vede dall'altra: tutte e due leggono e scrivono lo stesso file delle modifiche.

> [!NOTE]
> Bayerz è in pre-alpha. Quello che descrivono queste pagine funziona oggi, ma formati e comandi
> possono ancora cambiare da una versione all'altra. Le fotocamere provate, una per una, sono in
> [Fotocamere supportate](../file-formats/supported-cameras.md).

## Che cosa funziona oggi

- La lettura dei file OM System / Olympus ORF, Panasonic RW2 (da GH1 a GH7, G9 e G9 Mark II, S1,
  S1R, S5), Sony ARW, Canon CR2 e CR3, Nikon NEF e NRW, Pentax PEF, Samsung SRW, Leica RWL,
  Fujifilm RAF (sensori X-Trans e Bayer) e DNG, dentro un programma sigillato.
- Lo sviluppo sulla scheda grafica (Vulkan), con il processore come riserva: i due danno la stessa
  immagine a meno di un livello su 8 bit.
- I moduli: pixel caldi, ricostruzione delle alte luci, aberrazione cromatica e frange viola,
  riduzione del rumore raw, correzioni dell'obiettivo lette dal file, ritaglio e raddrizzamento,
  bilanciamento del bianco (come scattata, automatico, i preset della fotocamera, temperatura e
  tinta, prelievo dalla foto), nitidezza di acquisizione, esposizione, filtro graduato, vignetta,
  contrasto locale, equalizzatore colore, bianco e nero, color grading, AgX e nitidezza; il ritocco
  (correggi e clona).
- Maschere per luminosità, colore, gradiente, ellisse o tracciato, da combinare, rifinire e
  riusare per nome.
- Cronologia con annulla e ripeti, istantanee, varianti, preset, e le modifiche di una foto copiate
  su un'altra.
- La camera oscura: foto in schede, la finestra per aprire i file del tuo desktop, zoom, indicatori
  di clipping, prima e dopo, una vista per valutare il colore, tre temi neutri.
- La Libreria, con le miniature sviluppate da Bayerz, JPEG, PNG, TIFF e WebP accanto ai RAW, e le foto confrontate affiancate.
- L'esportazione da una finestra o in secondo piano, con i profili colore di uscita, in JPEG, PNG e
  TIFF (8 o 16 bit) e WebP, senza perdita o con una qualità, una foto o una cartella intera alla volta.

## Che cosa non funziona ancora

- Il RAW High Efficiency di Nikon: la sua compressione è coperta da brevetti
  ([perché](../file-formats/supported-files.md#nikon-high-efficiency)).
- Altri formati RAW (Hasselblad…).
- La selezione automatica del soggetto o del cielo.
- Windows e macOS (i lavori sono iniziati).

## Come leggere queste pagine

Le pagine seguono l'ordine dell'elenco di lato:

1. **Per iniziare**: [Installazione](install.md), poi [La tua prima foto](first-photo.md).
2. **Come funziona Bayerz**: che cos'è un file RAW, perché Bayerz lavora sulla
   [luce della scena](../how-it-works/scene-referred.md), e
   [la pipeline](../how-it-works/pipeline.md) che una foto attraversa. Le parole che non conosci
   sono nel [Glossario](../how-it-works/glossary.md).
3. **La Libreria**, **Il visualizzatore** e **La camera oscura**, le tre cose che fa Bayerz. La
   parte sulla camera oscura spiega anche [come si conservano le modifiche](../editing/edits.md),
   le maschere e [che cosa fa ogni modulo](../modules/overview.md).
4. **Diario di studio**: [come è fatto Bayerz](../notes/project.md) e che cosa impariamo per strada.
5. **Formati dei file** e **Aiuto**.
6. **Riga di comando**, per ultima: non serve mai per modificare una foto, ma può sviluppare una
   cartella intera in una volta. [Come leggere questa sezione](../command-line/reading.md) parte da
   zero.

Sul sito, l'elenco delle pagine si usa anche da tastiera: `Tab` passa da una voce all'altra,
`Invio` apre o chiude una parte, `→` la apre e `←` la chiude. Per primo arriva il collegamento
**Vai al contenuto**, per saltare subito al testo.
