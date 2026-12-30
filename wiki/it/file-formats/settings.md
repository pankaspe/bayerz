# settings.zon

Dove la camera oscura conserva le impostazioni, e cosa puoi cambiare a mano.

Il file si chiama `settings.zon` e sta nella cartella di Bayerz, `$XDG_CONFIG_HOME/bayerz`, oppure
`~/.config/bayerz` se quella variabile non è impostata. Bayerz lo scrive appena cambi
un'impostazione nella finestra, o quando rilasci se stai trascinando il bordo della barra laterale.
Le opzioni che dai a `bayerz darkroom` dalla riga di comando non vengono mai salvate qui.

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
| `log` | Cosa scrive [il registro](../darkroom/settings.md#the-log): `.errors`, `.detailed` | `.errors` |
| `interface_size` | Quanto è grande l'interfaccia, in percento: 90, 100, 110, 125 o 150 | 100 |
| `graphics_card` | `.automatic`, `.off` (il processore), o i numeri di una scheda come li mostra `lspci -n`, `"1002:73ef"` | `.automatic` |
| `density` | Quanto sono vicine le righe della barra laterale: `.normal`, `.compact` | `.normal` |
| `sidebar_side` | Da che lato della foto sta la barra laterale: `.right`, `.left` | `.right` |
| `navigator` | Il [navigatore](../darkroom/viewing.md#the-navigator) sopra una foto ingrandita: `.shown`, `.hidden` | `.shown` |

Puoi modificare il file a mano. Se un valore non è valido, quell'impostazione torna al valore
predefinito, ricevi un avviso con il numero della riga, e le altre impostazioni vengono lette
normalmente. Se l'intero file non si può leggere, tutte le impostazioni tornano ai valori
predefiniti. In entrambi i casi la finestra si apre.

Se il file è stato scritto da un Bayerz più nuovo, questa versione legge le impostazioni che conosce
e non lo sovrascrive mai. Funziona anche un file di una versione più vecchia, e le impostazioni che
ancora non contiene prendono questi valori:

- schema 1 (prima della 0.10.17): il grafico predefinito;
- schema 2 (prima della 0.11.6): i moduli aperti uno alla volta;
- schema 3 (prima della 0.11.40): esportazione in sRGB;
- schema 4 (prima della 0.12.4): le miniature di Bayerz;
- schema 5 (prima della 0.12.5): miniature larghe 172 pixel;
- schema 6 (prima della 0.12.8): la lingua del sistema;
- schema 7 (prima della 0.12.11): la Libreria in righe, con i nomi;
- schema 8 (prima della 0.12.12): la barra dei filtri visibile;
- schema 9 (prima della 0.12.16): la striscia della camera oscura visibile;
- schema 10 (prima della 0.12.18): le animazioni attive;
- schema 11 (prima della 0.12.21): la striscia a 54 pixel;
- schema 12 (prima della 0.12.22): le cartelle ad albero;
- schema 13 (prima della 0.12.28): solo gli errori nel registro;
- schema 14 (prima della 0.13.3): l'interfaccia al 100 %;
- schema 15 (prima della 0.13.5): la scheda grafica migliore;
- schema 16 (prima della 0.13.6): la barra laterale a destra, con le righe a densità normale;
- schema 17 (prima della 0.13.7): il navigatore visibile.
