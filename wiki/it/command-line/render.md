# render

Sviluppa file RAW in PNG, TIFF, JPEG o WebP: uno, o un'intera cartella.

```console
bayerz render FILE... -o OUT [OPTIONS]
```

Sviluppa l'immagine che la fotocamera intendeva (il suo ritaglio), con le modifiche della foto: bilanciamento del bianco come scattato, demosaicizzazione, dai colori della fotocamera a Rec. 2020 lineare, i moduli delle modifiche, i toni di AgX fino allo spazio colore d'uscita (sRGB a meno che `--profile` non ne indichi un altro). Ogni file dice in che spazio è: un
profilo ICC incluso in TIFF, JPEG e WebP, e nel PNG per gli spazi diversi da sRGB (il PNG segna sRGB con un suo blocco).

| Opzione | Che cosa fa |
| --- | --- |
| `-o OUT` | Il file da scrivere, o una cartella (o un percorso che finisce con `/`) per più immagini. Il formato segue l'estensione: `.png`, `.tif`/`.tiff`, `.jpg`/`.jpeg`. |
| `--format png\|tiff\|jpeg` | Il formato, quando non deve deciderlo l'estensione. |
| `--depth 8\|16` | I bit per canale: 16 se non lo indichi per il TIFF, e per il PNG in `prophoto` o `rec2020`; altrimenti 8. JPEG e WebP sono sempre a 8 (in quegli spazi ampi una nota avverte che si possono vedere delle bande). |
| `--quality 1-100` | La qualità del JPEG, 90 se non la indichi, e quella del WebP: senza, un WebP è senza perdita. |
| `--profile NAME\|FILE` | Lo spazio colore scritto, sRGB se non lo indichi: `srgb`, `display-p3`, `adobe-rgb` (compatibile con Adobe RGB (1998)), `prophoto` (ROMM RGB) o `rec2020`, ognuno con il profilo di Bayerz incluso; `cmyk` (una stampa generica su carta patinata, TIFF o JPEG); oppure il file di un profilo ICC, incluso così com'è: uno spazio RGB fatto di una matrice e di curve (quasi tutti i profili di schermi e di spazi di lavoro), o un profilo RGB o CMYK fatto di tabelle (quello di una tipografia). Vedi [Spazi colore d'uscita](#spazi-colore-duscita). |
| `--export-preset NAME` | Dimensione, formato, qualità, bit, spazio colore, nitidezza e metadati da un preset di esportazione, come li ha la [finestra di esportazione](../darkroom/export.md) della camera oscura: `web`, `instagram`, `full`, `print`, o uno salvato nella finestra (con il suo nome). Un'opzione data accanto vince, e l'estensione di `-o` vince sul formato del preset. Dove la finestra userebbe il profilo colore delle Impostazioni si usa sRGB, a meno che `--profile` non dica altro. |
| `--gps` | Conserva dove è stata scattata la foto (la posizione GPS), che altrimenti viene omessa. Vedi [Metadati](#metadati). |
| `--no-metadata` | Non scrive nessun metadato del RAW, nemmeno il nome di Bayerz. |
| `--size N` | Il lato più lungo, in pixel (mai più grande della foto). Ogni pixel è la media della zona che copre. |
| `--sharpen-for screen\|print[:low\|standard\|high]` | Rende nitido il risultato alla sua dimensione, dopo `--size`: `screen` con un raggio di mezzo pixel, `print` di un pixel e più forte; `standard` se non dici altro. Vedi [Nitidezza](../modules/sharpen.md). |
| `--region X,Y,W,H` | Sviluppa solo quella parte della foto dritta (di quella ritagliata, quando le modifiche hanno un ritaglio): gli stessi pixel che ha in quella intera. |
| `--ev STOPS` | L'esposizione della foto in stop (da -10 a 10; senza, quella della fotocamera: +0.37 sulla OM-1), solo per questa volta. È come `--set exposure.ev=STOPS`. |
| `--set KEY=VALUE` | Imposta un parametro solo per questa volta, sopra le modifiche salvate; si può ripetere. `exposure:sky.ev=-0.5` aggiunge un'istanza. |
| `--edit SIDECAR` | Usa un altro file delle modifiche invece di quello accanto alla foto. |
| `--no-sidecar` | Ignora il file delle modifiche: l'aspetto iniziale. |
| `--variant NAME` | Usa quella variante delle modifiche invece di quella attuale. |
| `--backend auto\|gpu\|cpu` | Dove viene sviluppata la foto. `auto` (se non dici altro) usa la scheda grafica quando ce n'è una adatta, e il processore quando non c'è o quando la scheda si blocca. |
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

I toni finiscono nello spazio scelto: i suoi colori vengono scritti direttamente lì dentro, e si tagliano solo quelli che quello spazio non può contenere. sRGB è ciò che si aspettano il web e quasi tutti gli schermi: usalo per tutto ciò che condividi. Display P3 va bene per telefoni, tablet e Mac recenti. Adobe RGB è quello che accettano molti laboratori di stampa. ProPhoto e
Rec. 2020 sono spazi ampi per conservare un TIFF a 16 bit da modificare ancora; a 8 bit mostrano degli scalini nei cieli uniformi.

| Nome | Spazio | Curva |
| --- | --- | --- |
| `srgb` | sRGB (IEC 61966-2-1) | sRGB |
| `display-p3` | Display P3 | sRGB |
| `adobe-rgb` | compatibile con Adobe RGB (1998) | potenza 2,2 (563/256) |
| `prophoto` | ProPhoto RGB (ROMM) | potenza 1,8, dritta vicino al nero |
| `rec2020` | ITU-R BT.2020 | BT.2020 |

I profili inclusi sono fatti da Bayerz (ICC versione 4, liberi da usare). Il file di un profilo può descrivere uno spazio RGB con tre primari e una curva per canale (versione 2 o 4), o essere fatto di tabelle (lut8, lut16, lutAtoB/BtoA), RGB o CMYK; i profili in grigio, a più inchiostri, d'ingresso e di collegamento vengono rifiutati, dicendo il motivo.

### CMYK per la stampa

`--profile cmyk` scrive in CMYK per una generica stampa offset su carta patinata: un modello di Bayerz, con carta e inchiostri ai valori di riferimento di ISO 12647-2 per la carta patinata, al massimo il 300 % di inchiostro, il grigio sostituito dal nero come fa un GCR medio. È una scelta sensata quando una tipografia chiede «CMYK» senza un profilo; quando ti dà il suo, usa quel
file (`--profile shop.icc`): l'immagine passa allora per quel profilo. In entrambi i casi:

- solo TIFF (8 o 16 bit) e JPEG contengono CMYK; PNG e WebP vengono rifiutati;
- l'immagine passa per la tabella **percettiva** del profilo con la **compensazione del punto di nero**: il nero più profondo della foto cade sul più scuro che la macchina stampa, e i colori che non può stampare vengono spostati verso il più vicino che può, conservando la tonalità;
- il profilo è incluso (circa 0,5 MB per quello di Bayerz), così la tipografia e gli altri programmi leggono il file nel modo giusto;
- la camera oscura continua a mostrare sRGB: come sarà la stampa (il bianco della carta, neri più chiari) non si vede ancora in anteprima.

Il profilo generico di Bayerz non è FOGRA39 e non pretende di corrispondergli; è libero da usare (CC0).

## Metadati

Ciò che il RAW dice di sé va nell'immagine scritta: fotocamera, numero di serie, proprietario (artista e copyright, quando la fotocamera li ha), obiettivo, data dello scatto, tempo, diaframma, ISO, compensazione dell'esposizione, focale, programma, misurazione, flash e bilanciamento del bianco. Il software è scritto come `Bayerz` e la sua versione, l'orientamento come dritto
(l'immagine è già girata), e lo spazio colore come sRGB o, per qualunque altro profilo, non calibrato (il resto lo dice il profilo incluso). Il JPEG li porta in un segmento EXIF, il PNG in un blocco `eXIf`, il WebP in un blocco `EXIF`, il TIFF nei suoi campi.

Dove è stata scattata la foto viene omesso, a meno che non dai `--gps`: una foto condivisa con la sua posizione dice dov'eri. `--no-metadata` non scrive niente di tutto questo.

```console
bayerz render photo.ORF -o photo.jpg                # fotocamera, obiettivo, data, esposizione; senza posizione
bayerz render photo.ORF -o map.jpg --gps            # anche la posizione
bayerz render photo.ORF -o bare.png --no-metadata   # niente
```

## Molti file in una volta

Con più file, o quando `-o` è una cartella, ogni immagine ci va dentro con il suo nome e l'estensione del formato (JPEG a meno che `--format` non dica altro), ognuna con il suo file delle modifiche. I file vengono letti, sviluppati e scritti in parallelo, quanti insieme ne permette il computer: la prima riga dice quanti.

```console
bayerz render ~/Pictures/trip/*.ORF -o ~/Pictures/trip/jpeg/
```

Un file che non riesce non ferma gli altri. Ctrl-C smette di cominciarne di nuovi, conserva quelli finiti (ognuno scritto tutto o per niente) ed elenca il resto; un secondo Ctrl-C finisce subito. Il codice d'uscita è 1 se un file non è riuscito.

> [!NOTE]
> La scheda grafica e il processore danno la stessa immagine entro un livello su 8 bit, non gli stessi byte.
