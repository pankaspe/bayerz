# settings.zon

Dove la camera oscura conserva le sue impostazioni da una volta all'altra, e che cosa puoi cambiare a mano.

Il file è `settings.zon` nella cartella di Bayerz: `$XDG_CONFIG_HOME/bayerz`, oppure `~/.config/bayerz` quando quella variabile non c'è. Viene scritto appena cambi un'impostazione nella finestra (quando trascini il bordo della barra laterale: quando lasci). Le opzioni date a `bayerz darkroom` sulla riga di comando non vengono mai salvate.

```zig
.{
    .schema = 18,
    .theme = .dark,
    .clipping_marks = .colour,
    .backdrop = .grey,
    .margin = 24,
    .frame = 10,
    .sidebar_width = 320,
    .scope = .histogram,
    .modules_open = .one,
    .export_profile = .srgb,
    .thumbnails = .bayerz,
    .thumbnail_size = 172,
    .language = .automatic,
    .library_view = .rows,
    .library_names = .shown,
    .library_filters = .shown,
    .filmstrip = .shown,
    .filmstrip_size = 54,
    .animations = .shown,
    .folders = .tree,
    .log = .errors,
    .interface_size = 100,
    .graphics_card = .automatic,
    .density = .normal,
    .sidebar_side = .right,
    .navigator = .shown,
}
```

| Campo | Valori | Predefinito |
| --- | --- | --- |
| `theme` | `.light`, `.medium`, `.dark` | `.dark` |
| `clipping_marks` | `.colour`, `.stripes` | `.colour` |
| `backdrop` | `.grey` (18 %), `.theme`, `.black`, `.white` | `.grey` |
| `margin` | I pixel intorno alla foto, da 0 a 100 | 24 |
| `frame` | La cornice di valutazione, da 1 a 20 % del lato corto | 10 |
| `sidebar_width` | da 240 a 560 pixel | 320 |
| `scope` | In cima alla barra laterale: `.histogram`, `.waveform`, `.parade`, `.vectorscope` | `.histogram` |
| `modules_open` | I moduli della barra laterale si aprono uno alla volta (`.one`) o quanti vuoi (`.many`) | `.one` |
| `export_profile` | `.srgb`, `.display_p3`, `.adobe_rgb`, `.prophoto`, `.rec2020`, `.cmyk` | `.srgb` |
| `thumbnails` | Quelle della Libreria: `.bayerz` (le sue) o `.camera` (le anteprime della fotocamera) | `.bayerz` |
| `thumbnail_size` | La larghezza delle miniature della Libreria, da 96 a 320 pixel | 172 |
| `language` | `.automatic` (quella del sistema), `.english`, `.italian` | `.automatic` |
| `library_view` | La disposizione della Libreria: `.grid`, `.rows`, `.columns` | `.rows` |
| `library_names` | I nomi sotto le foto della Libreria: `.shown`, `.hidden` | `.shown` |
| `library_filters` | La [barra dei filtri](../library/filters.md) della Libreria: `.shown`, `.hidden` | `.shown` |
| `filmstrip` | La [striscia](../darkroom/window.md#the-filmstrip) della camera oscura: `.shown`, `.hidden` | `.shown` |
| `animations` | Se moduli, pannelli, menu e la foto mostrata in grande nella Libreria si muovono quando si aprono e si chiudono: `.shown`, `.reduced` | `.shown` |
| `filmstrip_size` | L'altezza delle immagini della striscia, da 40 a 200 pixel | 54 |
| `folders` | La scheda Cartelle della Libreria: `.tree`, `.pinned` | `.tree` |
| `log` | Che cosa scrive [il registro](../darkroom/settings.md#the-log): `.errors`, `.detailed` | `.errors` |
| `interface_size` | Quanto è grande l'interfaccia, in percento: 90, 100, 110, 125 o 150 | 100 |
| `graphics_card` | `.automatic`, `.off` (il processore), o i numeri di una scheda come li mostra `lspci -n`, `"1002:73ef"` | `.automatic` |
| `density` | Quanto sono vicine le righe della barra laterale: `.normal`, `.compact` | `.normal` |
| `sidebar_side` | Da che lato della foto sta la barra laterale: `.right`, `.left` | `.right` |
| `navigator` | Il [navigatore](../darkroom/viewing.md#the-navigator) sopra una foto ingrandita: `.shown`, `.hidden` | `.shown` |

Il file si può modificare a mano. Un valore che Bayerz rifiuta lascia quell'impostazione al suo valore predefinito, con un solo avviso che indica la riga; le altre impostazioni vengono lette comunque. Un file che non si può proprio leggere dà i valori predefiniti. Né l'uno né l'altro ferma la finestra. Di un file scritto da un Bayerz più nuovo si legge ciò
che questo conosce, e non viene mai sovrascritto. Un file di schema 1 (prima della 0.10.17) si legge così com'è, con il grafico predefinito; uno di schema 2 (prima della 0.11.6) con i moduli aperti uno alla volta; uno di schema 3 (prima della 0.11.40) esporta in sRGB; uno di schema 4 (prima della 0.12.4) mostra le miniature di Bayerz; uno di schema 5 (prima
della 0.12.5) a 172 pixel; uno di schema 6 (prima della 0.12.8) nella lingua del sistema; uno di schema 7 (prima della 0.12.11) dispone la Libreria in righe, con i nomi; uno di schema 8 (prima della 0.12.12) mostra la barra dei filtri; uno di schema 9 (prima della 0.12.16) mostra la striscia della camera oscura; uno di schema 10 (prima della 0.12.18) mostra le
animazioni; uno di schema 11 (prima della 0.12.21) mostra la striscia a 54 pixel; uno di schema 12 (prima della 0.12.22) le cartelle come un albero; uno di schema 13 (prima della 0.12.28) registra solo gli errori; uno di schema 14 (prima della 0.13.3) disegna l'interfaccia al 100 %; uno di schema 15 (prima della 0.13.5) usa la scheda grafica migliore; uno di
schema 16 (prima della 0.13.6) ha la barra laterale a destra, con le righe a densità normale; uno di schema 17 (prima della 0.13.7) mostra il navigatore.
