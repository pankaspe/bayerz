# File supportati

I file RAW che Bayerz sa leggere, e le immagini che sa scrivere.

## Legge

| Formato | Fotocamere | Note |
| --- | --- | --- |
| ORF | OM System e Olympus | Lo proviamo ogni giorno sulla OM-1; ogni valore è identico a quello di LibRaw su 1030 file reali. Funziona anche con OM-1 Mark II, OM-3, OM-5 e PEN, con quasi tutte le E-M, E-P, E-PL ed E-PM, con la PEN-F e con le vecchie E dalla E-1 alla E-620, compresi i file High Res (valori identici a quelli di LibRaw, sui file di ogni modello in [Fotocamere supportate](supported-cameras.md)). L'esposizione di partenza è quella che la fotocamera scrive nel file, anche alle sensibilità basse |
| RW2 | Panasonic Lumix | Le GH dalla GH1 alla GH7, la G9 e la G9 Mark II (compreso High Res) e quasi tutte le G, GF, GM e GX, anche con i nomi usati negli altri Paesi; anche le full frame della serie S, dalla S1 alla S9 e alla S1R II, e le compatte delle serie LX, FZ e TZ (ZS) e la L10. Sono i formati raw di Panasonic da 4 a 8, a 12, 14 e 16 bit; ogni valore è identico a quello di LibRaw, sui file di ogni modello in [Fotocamere supportate](supported-cameras.md). Bayerz rispetta il ritaglio delle proporzioni scelte nella fotocamera, corregge la distorsione dell'obiettivo registrata nel file e riempie i fotositi morti (salvati come zero) usando quelli vicini |
| ARW | Sony | 98 modelli provati, dalla A100 (2006) alla A1 II, alla FX2 e alla A9 III, le RX, le ZV e l'SR2 della R1: compressi con perdita, non compressi e senza perdita; ogni valore è identico a quello di LibRaw su 171 file. Bayerz rispetta le proporzioni scelte nella fotocamera e corregge la distorsione dell'obiettivo registrata nel file. Legge anche i **file senza perdita più piccoli (M e S)**, provati su sette corpi ([Small raw](#small-raw)). Non legge ancora i nuovi file compressi della A7 V e l'SRF della F828 |
| CR2 | Canon | Le EOS dalla 20D e 350D alla 5D Mark IV e 1D X Mark II, le EOS M fino alla M6, e le PowerShot G, S e SX che scrivono CR2; ogni valore è identico a quello di LibRaw, sui file di ogni modello in [Fotocamere supportate](supported-cameras.md). Bayerz rispetta le proporzioni scelte nella fotocamera e Highlight Tone Priority, e applica le correzioni dell'obiettivo fatte dalla fotocamera ([Obiettivo](../modules/lens.md)). Legge anche i file più piccoli **sRAW e mRAW**, dalla 40D alla 5D Mark IV ([Small raw](#small-raw)). Non legge ancora i dati grezzi che il firmware CHDK chiama CR2 |
| CR3 | Canon | Le EOS R dalla R e RP alla R5 Mark II e R6 Mark III, le 1D X Mark III, 90D, 250D e 850D, le EOS M50, M50 Mark II, M200 e M6 Mark II, le PowerShot G5 X Mark II, G7 X Mark III, SX70 HS e V1: RAW e C-RAW, a sensore intero o con ritaglio 1,6; ogni valore è identico a quello di LibRaw su 110 file di 29 nomi. Bayerz rispetta Highlight Tone Priority e applica le correzioni dell'obiettivo fatte dalla fotocamera ([Obiettivo](../modules/lens.md)). Di un Dual Pixel RAW sviluppa l'immagine normale. I file scattati in HDR PQ non contengono un JPEG da mostrare prima dello sviluppo. Non abbiamo provato il file di un'intera raffica RAW |
| NEF, NRW | Nikon | 86 modelli provati: la serie D dalla D1H alla D6, la serie 1, le Z e le Coolpix che scrivono RAW, con dati impacchettati, senza perdita e con perdita, a 12 e 14 bit; i valori sono quelli che legge LibRaw, sui file di ogni modello in [Fotocamere supportate](supported-cameras.md). Bayerz corregge la distorsione dell'obiettivo registrata dalle Z e dalle Coolpix dalla B700 in poi. Legge anche lo **small raw** di D4S e D810 ([Small raw](#small-raw)). Non legge [**High Efficiency**](#nikon-high-efficiency), la cui compressione è coperta da brevetti, la D1X, e la E5700, che ha un sensore con colori diversi da rosso, verde e blu |
| PEF | Pentax | Le *ist D, DL e DS, la serie K dalla K100D alla K-1 Mark II, K-3 Mark III e KF, le 645D e 645Z, e la GX-1L di Samsung, con dati compressi, impacchettati e semplici, a 12 e 14 bit; ogni valore è identico a quello di LibRaw. Bayerz rispetta la correzione delle alte luci. Di un file Pixel Shift sviluppa il primo scatto, e lo segnala. Indica l'obiettivo, a meno che più obiettivi abbiano lo stesso numero; non ne corregge la distorsione. La K-3 Mark III Monochrome si apre come foto in grigio |
| SRW | Samsung | Le NX dalla NX10 alla NX1 e NX500, la Galaxy NX, la NX mini, EX1, EX2F e WB2000, a 12 e 14 bit, con e senza perdita; ogni valore è identico a quello di LibRaw, o del convertitore di Adobe per la EX2F. Bayerz rispetta Smart Range. Indica l'obiettivo e ne corregge la distorsione come ha fatto la fotocamera, tranne che su NX1 e NX500 |
| RWL, RAW | Leica, Panasonic | Sono i formati di Panasonic con un altro nome: la Digilux 3, le D-Lux dalla 3 alla 7, le V-Lux 4, 5 e Typ 114, la C e la C-Lux, e le LX1 e FZ8 della stessa Panasonic; ogni valore è identico a quello di LibRaw |
| RAF | Fujifilm | I corpi X con sensore X-Trans, dalle X-Pro1, X-E1 e X100S alle X-T50, X-E5 e X100VI, e le X20, X30, X70, XQ1 e XQ2; tra quelli con sensore Bayer, le GFX dalla 50S alla 100RF, la serie X-A, X-T100 e X-T200, XF10, la prima X100, X10, X-S1, XF1, e le FinePix F, HS, S e SL che scrivono RAF. Non compressi o compressi, senza e con perdita, a 12, 14 e 16 bit; ogni valore è identico a quello di LibRaw, sui file di ogni modello in [Fotocamere supportate](supported-cameras.md). Bayerz rispetta la gamma dinamica al 200 o 400 % scelta nella fotocamera: la foto si apre luminosa come il suo JPEG, con più dettaglio nelle alte luci. Corregge la distorsione dell'obiettivo e gli angoli più scuri registrati nel file. I corpi EXR X10, X-S1 e XF1 salvano due scatti, e viene sviluppato il primo. Tutti i moduli funzionano anche sulle foto X-Trans, con una [nostra demosaicizzazione](../notes/x-trans.md). Non legge i sensori Super CCD (da S2 Pro a S5 Pro, da S5000 a S9600, S100FS) |
| DNG | Qualsiasi fotocamera, telefono o convertitore che scriva DNG Bayer, X-Trans, monocromatici o lineari | Bayerz esegue gli opcode del file: pixel difettosi, mappe di guadagno, tabelle e curve quando lo legge; distorsione, vignettatura e ombreggiatura dell'obiettivo con la riga [Obiettivo](../modules/lens.md) (droni DJI, telefoni). Se il bianco dichiarato è più alto del valore a cui i fotositi si fermano davvero, lo abbassa a quel valore, così le alte luci bruciate restano bianche. Un **DNG lineare** contiene pixel già demosaicizzati (ProRAW di Apple, Expert RAW di Samsung, il convertitore di Adobe): gli strumenti che lavorano sul mosaico del sensore (pixel caldi, riduzione rumore raw, aberrazione cromatica laterale) lì non vengono usati, e lo segnalano. Bayerz non applica la schiaritura zona per zona che chiedono i DNG dei telefoni (la *profile gain table*), quindi quelle foto si aprono più scure e più piatte che sul telefono. Non legge ancora i DNG compressi in **JPEG XL** (li scrivono alcuni telefoni recenti), in JPEG con perdita o in virgola mobile, e quelli di sensori a colori senza una matrice colore |

Bayerz riconosce anche come la fotocamera ha creato un file: High Res, Live ND/GND, HDR, focus
stacking, e il bracketing o la raffica di cui uno scatto fa parte (vedi
[info](../command-line/info.md)). La camera oscura lo mostra sulla scheda della foto e nella scheda
Info.

Altri formati RAW, come il 3FR di Hasselblad e l'X3F di Sigma, non sono ancora supportati. Quando
Bayerz non sa leggere un file spiega il motivo (con codice d'uscita 4) e non lo sviluppa affatto,
quindi non ottieni mai un'immagine a metà. Nella camera oscura, la scheda della foto riporta il nome
della fotocamera e ti permette di
[segnalarla](../darkroom/opening-photos.md#a-camera-not-supported-yet). Le fotocamere che abbiamo
provato sono elencate in [Fotocamere supportate](supported-cameras.md).

I file RAW vengono letti da `bayerz-decode`, un piccolo programma separato che il kernel tiene
isolato: può solo leggere quel file e restituire i pixel. Legge anche il JPEG della fotocamera,
quando abbini a quella un [Color grading](../modules/colour-grading.md#match). In quel caso legge il
JPEG, o l'anteprima dentro il RAW, a un ottavo della dimensione, e solo se è un JPEG baseline.

Le immagini finite compaiono nella [Libreria](../library/overview.md#pictures-that-are-not-raw) e
nel visualizzatore, ma non si possono sviluppare. Anche queste vengono lette da `bayerz-decode`.

| Formato | Si legge | Si rifiuta |
|---|---|---|
| **JPEG** (`.jpg`, `.jpeg`) | Baseline e progressivi, a 8 bit, in grigio o a colori | CMYK, a 12 bit, con codifica aritmetica |
| **PNG** (`.png`) | Tutti i tipi, da 1 a 16 bit, anche interlacciati | Nessuno |
| **TIFF** (`.tif`, `.tiff`) | In grigio, RGB o con una tavolozza, da 1 a 32 bit, anche in virgola mobile; senza compressione, LZW, ZIP, PackBits o JPEG; la prima pagina | CMYK, Lab, i dati di un sensore, le compressioni più rare |
| **WebP** (`.webp`) | Con e senza perdita; di un'animazione, il primo fotogramma | Nessuno |

Le zone trasparenti vengono mostrate sul bianco. I file con più di 134 milioni di pixel vengono
rifiutati.

Un JPEG troncato o danneggiato si apre comunque con la parte che si riesce a leggere, mentre il
resto è grigio.

### Small raw

Gli **sRAW e mRAW** di Canon, i file senza perdita **M e S** di Sony e lo **small raw** di Nikon
hanno meno pixel, e quei pixel sono già finiti. La fotocamera ha mescolato i colori dei fotositi, li
ha moltiplicati per il suo bilanciamento del bianco e ha salvato il colore una volta sola ogni due o
quattro pixel. Bayerz annulla quel bilanciamento, così il bilanciamento del bianco, i suoi preset e
i colori funzionano come sulla foto a dimensione piena, con la stessa esposizione.

Gli strumenti che lavorano sul mosaico del sensore non vengono usati su questi file, e le loro righe
lo segnalano: pixel caldi, riduzione rumore raw, aberrazione cromatica laterale e raggio automatico
della nitidezza di acquisizione. Una parte di quello che ha fatto la fotocamera non si può
annullare, e le alte luci bruciate conservano meno dettaglio che nel file a dimensione piena.

### Nikon High Efficiency

Bayerz non legge i file *High Efficiency* e *High Efficiency★* di Z 8, Z 9, Z f, Z6III, Z5II e
Z50II. La loro compressione, TicoRAW di intoPIX, è coperta da brevetti, e la lasciamo fuori finché
non sarà chiaro se un programma libero può includerla. Su quelle fotocamere imposta la registrazione
RAW sulla *compressione senza perdita*, che Bayerz legge completamente. Se hai già dei file High
Efficiency, puoi convertirli in DNG con DNG Converter di Adobe, che è gratuito.

## Scrive

| Formato | Profondità | Note |
| --- | --- | --- |
| JPEG | 8 bit | `--quality 1-100` (90 se non lo indichi); profilo ICC incluso; RGB o CMYK |
| TIFF | 8 o 16 bit | `--depth 16` per avere più margine se lo modifichi altrove; profilo ICC incluso; RGB o CMYK |
| PNG | 8 o 16 bit | Segnato come sRGB, o con il profilo ICC di un altro spazio |
| WebP | 8 bit | Senza perdita, o con una qualità (con perdita, colore a metà misura); profilo ICC incluso; al massimo 16383 pixel per lato |

Le immagini vengono scritte in sRGB, a meno che tu non scelga un altro spazio con `render --profile`
(Display P3, Adobe RGB, ProPhoto, Rec. 2020, CMYK per la stampa, o il file di un profilo ICC; vedi
[render](../command-line/render.md#output-colour-spaces)). `render` ricava il formato
dall'estensione del file o da `--format`. Se un'esportazione viene interrotta, non resta un file a
metà.

## I file di Bayerz

| File | Dove | Cosa contiene |
| --- | --- | --- |
| `photo.ORF.bz` | Accanto alla foto | Il [file delle modifiche](sidecar.md): le modifiche, la loro cronologia, istantanee e varianti |
| `NAME.bzp` | Nella cartella dei preset di Bayerz | Un [preset](../editing/presets.md) |
| `settings.zon` | `~/.config/bayerz` | Le [impostazioni](settings.md) della camera oscura |
