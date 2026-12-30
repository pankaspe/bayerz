# render

Sviluppa file RAW in PNG, TIFF, JPEG o WebP, uno alla volta o un'intera cartella.

```console
bayerz render FILE... -o OUT [OPTIONS]
```

Bayerz sviluppa l'immagine con il ritaglio della fotocamera e le modifiche della foto. Parte dal
bilanciamento del bianco dello scatto, passa per la demosaicizzazione, converte i colori della
fotocamera in Rec. 2020 lineare, applica i moduli delle modifiche e finisce con AgX, che adatta i
toni allo spazio colore d'uscita (sRGB, se non ne scegli un altro con `--profile`). Ogni file indica
in che spazio è. TIFF, JPEG e WebP contengono un profilo ICC, e così il PNG per gli spazi diversi da
sRGB (per sRGB ha un blocco apposito).

| Opzione | Cosa fa |
| --- | --- |
| `-o OUT` | Il file da scrivere, o una cartella (o un percorso che finisce con `/`) per più immagini. Il formato dipende dall'estensione: `.png`, `.tif`/`.tiff`, `.jpg`/`.jpeg`. |
| `--format png\|tiff\|jpeg` | Il formato, se non vuoi che dipenda dall'estensione. |
| `--depth 8\|16` | I bit per canale: 16 come predefinito per il TIFF, e per il PNG in `prophoto` o `rec2020`; 8 negli altri casi. JPEG e WebP sono sempre a 8 (in quegli spazi ampi una nota avverte che si possono vedere delle bande). |
| `--quality 1-100` | La qualità del JPEG, 90 come predefinita, e quella del WebP, che senza questa opzione è senza perdita. |
| `--profile NAME\|FILE` | Lo spazio colore del file, sRGB come predefinito: `srgb`, `display-p3`, `adobe-rgb` (compatibile con Adobe RGB (1998)), `prophoto` (ROMM RGB) o `rec2020`, ognuno con il profilo di Bayerz incluso; `cmyk` (una stampa generica su carta patinata, TIFF o JPEG); oppure il file di un profilo ICC, incluso così com'è: uno spazio RGB fatto di una matrice e di curve (quasi tutti i profili di schermi e di spazi di lavoro), o un profilo RGB o CMYK fatto di tabelle (quello di una tipografia). Vedi [Spazi colore d'uscita](#spazi-colore-duscita). |
| `--export-preset NAME` | Dimensione, formato, qualità, bit, spazio colore, nitidezza e metadati da un preset di esportazione, gli stessi della [finestra di esportazione](../darkroom/export.md) della camera oscura: `web`, `instagram`, `full`, `print`, o uno salvato nella finestra (con il suo nome). Se aggiungi un'altra opzione, vale quella, e l'estensione di `-o` vale più del formato del preset. Dove la finestra userebbe il profilo colore delle Impostazioni si usa sRGB, a meno che non indichi `--profile`. |
| `--gps` | Conserva dove è stata scattata la foto (la posizione GPS), che altrimenti viene omessa. Vedi [Metadati](#metadati). |
| `--no-metadata` | Non scrive nessun metadato del RAW, nemmeno il nome di Bayerz. |
| `--size N` | Il lato più lungo, in pixel (mai più grande della foto). Ogni pixel è la media della zona che copre. |
| `--sharpen-for screen\|print[:low\|standard\|high]` | Rende nitido il risultato alla sua dimensione, dopo `--size`: `screen` con un raggio di mezzo pixel, `print` di un pixel e più forte; `standard` come predefinito. Vedi [Nitidezza](../modules/sharpen.md). |
| `--region X,Y,W,H` | Sviluppa solo quella parte della foto raddrizzata (e ritagliata, se le modifiche hanno un ritaglio), con gli stessi pixel che ha nella foto intera. |
| `--ev STOPS` | L'esposizione della foto in stop (da -10 a 10; senza, quella della fotocamera: +0.37 sulla OM-1), solo per questa volta. È come `--set exposure.ev=STOPS`. |
| `--set KEY=VALUE` | Imposta un parametro solo per questa volta, sopra le modifiche salvate; si può ripetere. `exposure:sky.ev=-0.5` aggiunge un'istanza. |
| `--edit SIDECAR` | Usa un altro file delle modifiche invece di quello accanto alla foto. |
| `--no-sidecar` | Ignora il file delle modifiche: l'aspetto iniziale. |
| `--variant NAME` | Usa quella variante delle modifiche invece di quella attuale. |
| `--backend auto\|gpu\|cpu` | Dove viene sviluppata la foto. `auto` (predefinito) usa la scheda grafica quando ce n'è una adatta, e il processore quando non c'è o quando la scheda si blocca. |
| `--device N` | L'N-esimo dispositivo grafico elencato da Vulkan, invece del migliore. |
| `--jobs N` | Solo con più file: quanti se ne leggono insieme. |
| `--memory-limit SIZE` | Solo con più file: la memoria che possono usare in tutto, per esempio `4G`. Se non lo indichi, metà di quella libera. |

## Esempi

```console
bayerz render photo.ORF -o photo.jpg
bayerz render photo.ORF -o photo.tif --depth 16
bayerz render photo.ORF -o small.jpg --size 2000 --quality 85
bayerz render photo.ORF -o web.jpg --size 2000 --sharpen-for screen
bayerz render photo.ORF -o insta.jpg --export-preset instagram
bayerz render photo.ORF -o detail.png --region 1000,1500,800,600
bayerz render photo.ORF -o bright.jpg --ev 1 --no-sidecar
bayerz render photo.ORF -o print.tif --profile adobe-rgb
bayerz render photo.ORF -o archive.tif --profile prophoto --depth 16
bayerz render photo.ORF -o screen.jpg --profile ~/my-display.icc
bayerz render photo.ORF -o press.tif --profile cmyk --depth 8
bayerz render photo.ORF -o press.tif --profile ~/PrintShop_Coated.icc
```

## Spazi colore d'uscita

AgX lavora direttamente nello spazio che scegli, quindi vengono tagliati solo i colori che quello
spazio non può contenere. Quale usare dipende da dove andrà l'immagine:

- **sRGB** è quello che si aspettano il web e quasi tutti gli schermi. Usalo per tutto quello che
  condividi.
- **Display P3** va bene per telefoni, tablet e Mac recenti.
- **Adobe RGB** è accettato da molti laboratori di stampa.
- **ProPhoto** e **Rec. 2020** sono spazi ampi, per un TIFF a 16 bit che vuoi modificare ancora. A 8
  bit mostrano degli scalini nei cieli uniformi.

| Nome | Spazio | Curva |
| --- | --- | --- |
| `srgb` | sRGB (IEC 61966-2-1) | sRGB |
| `display-p3` | Display P3 | sRGB |
| `adobe-rgb` | compatibile con Adobe RGB (1998) | potenza 2,2 (563/256) |
| `prophoto` | ProPhoto RGB (ROMM) | potenza 1,8, dritta vicino al nero |
| `rec2020` | ITU-R BT.2020 | BT.2020 |

I profili inclusi sono fatti da Bayerz (ICC versione 4, liberi da usare). Il file di un tuo profilo
può descrivere uno spazio RGB con tre primari e una curva per canale (versione 2 o 4), o essere
fatto di tabelle (lut8, lut16, lutAtoB/BtoA), RGB o CMYK. I profili in grigio, a più inchiostri,
d'ingresso e di collegamento vengono rifiutati, con il motivo.

### CMYK per la stampa

`--profile cmyk` scrive in CMYK per una generica stampa offset su carta patinata. Usa un modello di
Bayerz, con carta e inchiostri ai valori di riferimento di ISO 12647-2 per la carta patinata, al
massimo il 300 % di inchiostro, e il grigio sostituito dal nero come fa un GCR medio. È una scelta
sensata quando una tipografia chiede «CMYK» senza darti un profilo. Se te ne dà uno, usa quel file
(`--profile shop.icc`) e l'immagine viene convertita con quello. In entrambi i casi:

- solo TIFF (8 o 16 bit) e JPEG possono contenere CMYK, mentre PNG e WebP vengono rifiutati;
- l'immagine passa per la tabella **percettiva** del profilo con la **compensazione del punto di
  nero**. Il nero più profondo della foto diventa il più scuro che la macchina può stampare, e i
  colori non stampabili si spostano verso il più vicino che lo è, conservando la tonalità;
- il profilo è incluso nel file (circa 0,5 MB per quello di Bayerz), così la tipografia e gli altri
  programmi lo leggono correttamente;
- la camera oscura mostra ancora sRGB. Non puoi ancora vedere in anteprima come sarà la stampa, con
  il bianco della carta e i neri più chiari.

Il profilo generico di Bayerz non è FOGRA39 e non pretende di corrispondergli. È libero da usare
(CC0).

## Metadati

L'immagine conserva le informazioni del RAW: fotocamera, numero di serie, proprietario (artista e
copyright, se la fotocamera li ha), obiettivo, data dello scatto, tempo, diaframma, ISO,
compensazione dell'esposizione, focale, programma, misurazione, flash e bilanciamento del bianco. Il
software è indicato come `Bayerz` con la sua versione, e l'orientamento come normale, perché
l'immagine è già ruotata. Lo spazio colore è indicato come sRGB o, per qualsiasi altro profilo, come
non calibrato, e i dettagli li dà il profilo incluso. Il JPEG conserva tutto questo in un segmento
EXIF, il PNG in un blocco `eXIf`, il WebP in un blocco `EXIF` e il TIFF nei suoi campi.

Il luogo dello scatto viene lasciato fuori se non aggiungi `--gps`, perché chi riceve la foto
potrebbe vedere dov'eri. Con `--no-metadata` non viene scritto nulla.

```console
bayerz render photo.ORF -o photo.jpg                # fotocamera, obiettivo, data, esposizione; senza posizione
bayerz render photo.ORF -o map.jpg --gps            # anche la posizione
bayerz render photo.ORF -o bare.png --no-metadata   # niente
```

## Molti file in una volta

Se indichi più file, o se `-o` è una cartella, ogni immagine viene scritta lì con il suo nome e
l'estensione del formato (JPEG, se non ne scegli un altro con `--format`), e ognuna usa il suo file
delle modifiche. Bayerz lavora su tanti file insieme quanti ne permette il computer, e la prima riga
ti dice quanti.

```console
bayerz render ~/Pictures/trip/*.ORF -o ~/Pictures/trip/jpeg/
```

Se un file non riesce, gli altri proseguono. Premi Ctrl-C per fermarti: non vengono iniziati nuovi
file, quelli finiti restano (sempre completi) e gli altri vengono elencati. Premilo ancora per
uscire subito. Il codice d'uscita è 1 se almeno un file non è riuscito.

> [!NOTE]
> La scheda grafica e il processore danno la stessa immagine entro un livello su 8 bit, quindi i
> file possono non essere identici byte per byte.
