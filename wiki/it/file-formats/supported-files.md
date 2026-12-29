# File supportati

I file RAW che Bayerz legge e le immagini che scrive.

## Legge

| Formato | Fotocamere | Note |
| --- | --- | --- |
| ORF | OM System e Olympus | Provato ogni giorno sulla OM-1; ogni valore identico a quello di LibRaw su 1030 file veri. Anche OM-3, OM-5, OM-5 Mark II, E-M1 Mark II, E-M5 Mark II, E-M10, E-P5 e le vecchie E-1, E-10, E-20, compresi i file High Res (identici a quelli di LibRaw su un campione ciascuna) |
| RW2 | Panasonic Lumix | GH1, GF1, GH2, GH3, GH4, GH5, GH5S, GH5 Mark II, G9, e le attuali GH6, GH7 e G9 Mark II (compreso High Res), e i corpi di quegli anni; anche le full frame S1, S1R e S5: i formati raw di Panasonic da 4 a 8 a 12 e 14 bit; ogni valore identico a quello di LibRaw su 27 file. Il ritaglio delle proporzioni scelte nella fotocamera viene rispettato, la distorsione dell'obiettivo che la fotocamera registra viene annullata, e i fotositi morti (salvati come zero) vengono riempiti con i loro vicini |
| ARW | Sony | 98 modelli provati, dalla A100 (2006) alla A1 II, alla FX2 e alla A9 III, le RX e le ZV e l'SR2 della R1: compressi (con perdita), non compressi e senza perdita; ogni valore identico a quello di LibRaw su 171 file. Le proporzioni scelte nella fotocamera vengono rispettate e la distorsione dell'obiettivo che la fotocamera registra viene annullata. Si leggono anche i **file senza perdita più piccoli (M e S)**, su sette corpi provati ([Small raw](#small-raw)). Non ancora: i nuovi file compressi della A7 V, l'SRF della F828 |
| CR2 | Canon | Le EOS dalla 20D e 350D alla 5D Mark IV e 1D X Mark II, le EOS M fino alla M6, e le PowerShot G, S e SX che scrivono CR2: ogni valore identico a quello di LibRaw, sui file di ogni modello in [Fotocamere supportate](supported-cameras.md). Le proporzioni scelte nella fotocamera e Highlight Tone Priority vengono rispettate. Vengono fatte anche le correzioni dell'obiettivo che ha fatto la fotocamera, sulle compatte dalla G16 e S120 in poi ([Obiettivo](../modules/lens.md)). Si leggono anche i più piccoli **sRAW e mRAW**, dalla 40D alla 5D Mark IV ([Small raw](#small-raw)). Non ancora: i dati grezzi che il firmware CHDK chiama CR2 |
| CR3 | Canon | Le EOS R dalla R e RP alla R5 Mark II e R6 Mark III, le 1D X Mark III, 90D, 250D e 850D, le EOS M50, M50 Mark II, M200 e M6 Mark II, le PowerShot G5 X Mark II, G7 X Mark III, SX70 HS e V1: RAW e C-RAW, sensore intero o ritaglio 1,6; ogni valore identico a quello di LibRaw su 110 file di 29 nomi. Highlight Tone Priority viene rispettato. Di un Dual Pixel RAW si sviluppa l'immagine normale. Vengono fatte anche le correzioni dell'obiettivo che ha fatto la fotocamera ([Obiettivo](../modules/lens.md)). Un file scattato in HDR PQ non ha dentro un JPEG da guardare prima dello sviluppo. Il file di un'intera raffica RAW non è stato provato |
| NEF, NRW | Nikon | 86 modelli provati: la serie D dalla D1H alla D6, la serie 1, le Z, e le Coolpix che scrivono RAW: a bit impacchettati, senza perdita e con perdita, a 12 e 14 bit; i valori letti sono quelli che legge LibRaw, sui file di ogni modello in [Fotocamere supportate](supported-cameras.md). La distorsione dell'obiettivo che una Z registra viene annullata. Si legge anche lo **small raw** di D4S e D810 ([Small raw](#small-raw)). Non si leggono: [**High Efficiency**](#nikon-high-efficiency), la cui compressione è coperta da brevetti, la D1X, e la E5700, il cui sensore ha colori diversi da rosso, verde e blu |
| PEF | Pentax | Le *ist D, DL e DS, la serie K dalla K100D alla K-1 Mark II, K-3 Mark III e KF, le 645D e 645Z, e la GX-1L di Samsung: compressi, a bit impacchettati e semplici, a 12 e 14 bit; ogni valore identico a quello di LibRaw. La correzione delle alte luci viene rispettata. Di un file Pixel Shift si sviluppa il primo scatto, e Bayerz lo dice. L'obiettivo non viene indicato, e la sua distorsione non è corretta. La K-3 Mark III Monochrome si apre come una foto in grigio |
| SRW | Samsung | Le NX dalla NX10 alla NX1 e NX500, la Galaxy NX, la NX mini, EX1, EX2F e WB2000, a 12 e 14 bit, con e senza perdita; ogni valore identico a quello di LibRaw, o del convertitore di Adobe sulla EX2F. Smart Range viene rispettato. La distorsione dell'obiettivo non è corretta |
| RWL, RAW | Leica, Panasonic | I formati di Panasonic con un altro nome: la Digilux 3, le D-Lux dalla 3 alla 7, le V-Lux 4, 5 e Typ 114, la C e la C-Lux, e le LX1 e FZ8 di Panasonic stessa; ogni valore identico a quello di LibRaw |
| RAF | Fujifilm | I corpi X con sensore X-Trans, dalle X-Pro1, X-E1 e X100S alle X-T50, X-E5 e X100VI, le X20, X30, X70, XQ1 e XQ2; e quelli con sensore Bayer: le GFX dalla 50S alla 100RF, la serie X-A, X-T100 e X-T200, XF10, X100 (la prima), X10, X-S1, XF1, e le FinePix F, HS, S e SL che scrivono RAF: non compressi, compressi senza e con perdita, a 12, 14 e 16 bit; ogni valore identico a quello di LibRaw, sui file di ogni modello in [Fotocamere supportate](supported-cameras.md). La gamma dinamica della fotocamera al 200 o 400 % viene rispettata: la foto si apre chiara come il suo JPEG, con più dettaglio nelle alte luci. La distorsione dell'obiettivo e gli angoli più scuri che la fotocamera registra vengono annullati. I corpi EXR, X10, X-S1 e XF1 contengono due scatti: si sviluppa il primo. Tutti i moduli funzionano anche sulle foto X-Trans, con una [demosaicizzazione nostra](../notes/x-trans.md). Non si leggono: i sensori Super CCD (da S2 Pro a S5 Pro, da S5000 a S9600, S100FS) |
| DNG | Qualunque fotocamera, telefono o convertitore che scriva DNG Bayer, X-Trans, monocromatici o lineari | Gli opcode del file vengono eseguiti: pixel difettosi, mappe di guadagno, tabelle e curve quando viene letto; distorsione, vignettatura e ombreggiatura dell'obiettivo dalla riga [Obiettivo](../modules/lens.md) (droni DJI, telefoni). Un bianco dichiarato sopra il valore a cui i fotositi si fermano davvero viene abbassato a quello, così le alte luci bruciate restano bianche. Un **DNG lineare** contiene pixel già demosaicizzati (ProRAW di Apple, Expert RAW di Samsung, il convertitore di Adobe): ciò che lavora sul mosaico del sensore (pixel caldi, riduzione rumore raw, aberrazione cromatica laterale) lì non viene usato, e lo dice. La schiarita che il DNG di un telefono chiede zona per zona (la sua *profile gain table*) non viene seguita: una foto così si apre più scura e più piatta che sul telefono. Non si leggono ancora i DNG compressi in **JPEG XL** (li scrivono alcuni telefoni recenti), in JPEG con perdita o in virgola mobile, e quelli di sensori a colori senza una matrice colore |

Bayerz legge anche da che cosa la fotocamera ha fatto un file: High Res, Live ND/GND, HDR, focus stacking, e il bracketing o la raffica a cui uno scatto appartiene (vedi [info](../command-line/info.md)); la camera oscura lo mostra sulla scheda della foto e nella scheda Info.

Altri formati RAW (3FR di Hasselblad, X3F di Sigma…) non si leggono ancora. Un file che Bayerz non sa leggere viene rifiutato con un messaggio che dice perché (codice d'uscita 4), mai sviluppato a metà. Nella camera oscura la sua scheda dice il nome della fotocamera e offre di [segnalarla](../darkroom/opening-photos.md#a-camera-not-supported-yet). Le
fotocamere provate una per una sono in [Fotocamere supportate](supported-cameras.md).

Ogni RAW viene letto da `bayerz-decode`, un piccolo programma separato e sigillato dal kernel: può leggere quel solo file e restituire i pixel, nient'altro. Lo stesso vale per il JPEG della fotocamera, quando un [Color grading](../modules/colour-grading.md#match) viene abbinato alla fotocamera: il programma isolato lo legge (o legge l'anteprima dentro il
RAW) a un ottavo della sua dimensione, solo JPEG baseline.

Le immagini finite si vedono nella [Libreria](../library/overview.md#pictures-that-are-not-raw) e nel visualizzatore, senza
svilupparle. Anche loro le legge `bayerz-decode`.

| Formato | Si legge | Si rifiuta |
|---|---|---|
| **JPEG** (`.jpg`, `.jpeg`) | Baseline e progressivi, a 8 bit, in grigio o a colori | CMYK, a 12 bit, con codifica aritmetica |
| **PNG** (`.png`) | Tutti i tipi, da 1 a 16 bit, anche interlacciati | Nessuno |
| **TIFF** (`.tif`, `.tiff`) | In grigio, RGB o con una tavolozza, da 1 a 32 bit, anche in virgola mobile; senza compressione, LZW, ZIP, PackBits o JPEG; la prima pagina | CMYK, Lab, i dati di un sensore, le compressioni più rare |
| **WebP** (`.webp`) | Con e senza perdita; di un'animazione, il primo fotogramma | Nessuno |

Ciò che è trasparente è posato sul bianco. Un file di più di 134 milioni di pixel viene rifiutato.

### Small raw

Gli **sRAW e mRAW** di Canon, i file senza perdita **M e S** di Sony e lo **small raw** di Nikon contengono meno pixel, già finiti: la fotocamera ha già mescolato i colori dei suoi fotositi, li ha moltiplicati per il suo bilanciamento del bianco, e ha salvato una volta sola il colore di ogni due o quattro pixel. Bayerz annulla quel bilanciamento, così il
bilanciamento del bianco, i suoi preset e i colori funzionano come sulla foto a dimensione piena, e l'esposizione è la stessa. Ciò che lavora sul mosaico del sensore lì non viene usato, e lo dice: pixel caldi, riduzione rumore raw, aberrazione cromatica laterale, il raggio automatico della nitidezza di acquisizione. La scelta della fotocamera non si può
annullare: le alte luci bruciate contengono meno che nel file a dimensione piena.

### Nikon High Efficiency

I file *High Efficiency* e *High Efficiency★* di Z 8, Z 9, Z f, Z6III, Z5II e Z50II non si leggono. La loro compressione, TicoRAW di intoPIX, è coperta da brevetti, e Bayerz la lascia fuori finché non sarà chiaro che un programma libero può includerla. Su quelle fotocamere scegli per il RAW la *compressione senza perdita*, che si apre del tutto. I file già
scattati in High Efficiency si possono convertire in DNG con il DNG Converter di Adobe, gratuito.

## Scrive

| Formato | Profondità | Note |
| --- | --- | --- |
| JPEG | 8 bit | `--quality 1-100` (90 se non lo indichi); profilo ICC incluso; RGB o CMYK |
| TIFF | 8 o 16 bit | `--depth 16` per avere più margine se lo modifichi altrove; profilo ICC incluso; RGB o CMYK |
| PNG | 8 o 16 bit | Segnato come sRGB, o con il profilo ICC di un altro spazio |
| WebP | 8 bit | Senza perdita, o con una qualità (con perdita, colore a metà misura); profilo ICC incluso; al massimo 16383 pixel per lato |

Le immagini sono in sRGB a meno che `render --profile` non indichi un altro spazio (Display P3, Adobe RGB, ProPhoto, Rec. 2020, CMYK per la stampa, o il file di un profilo ICC: vedi [render](../command-line/render.md#output-colour-spaces)). `render` sceglie il formato dall'estensione del file, o da `--format`. Un'immagine viene scritta tutta o per niente:
un'esportazione interrotta non lascia mai mezzo file.

## I file di Bayerz

| File | Dove | Che cosa |
| --- | --- | --- |
| `photo.ORF.bz` | Accanto alla foto | Il [file delle modifiche](sidecar.md): le modifiche, la loro cronologia, istantanee e varianti |
| `NAME.bzp` | Nella cartella dei preset di Bayerz | Un [preset](../editing/presets.md) |
| `settings.zon` | `~/.config/bayerz` | Le [impostazioni](settings.md) della camera oscura |
