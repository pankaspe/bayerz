# darkroom

Apre le foto nella camera oscura, una finestra per svilupparle a occhio.

```console
bayerz darkroom [FILE...] [OPTIONS]
```

Apre ogni FILE in una scheda; una cartella si apre nella Libreria; senza niente, la Libreria della cartella in cui sei. Una foto più grande di quanto la scheda grafica può contenere (più di 134 milioni di pixel, o più della sua memoria) viene sviluppata invece sul processore. La finestra è descritta in [La camera oscura](../darkroom/window.md).

| Opzione | Che cosa fa |
| --- | --- |
| `--cpu` | Sviluppa e disegna sul processore invece che sulla scheda grafica, per questa volta. |
| `--language auto\|en\|it` | La lingua dell'interfaccia, per questa volta (auto: quella del sistema). |
| `--theme light\|medium\|dark` | Il grigio dell'interfaccia, per questa volta. |
| `--stripes` | Le zone bruciate mostrate a strisce invece che con un colore. |
| `--backdrop grey\|theme\|black\|white` | Che cosa c'è dietro la foto. |
| `--margin PX` | Lo spazio intorno alla foto, in pixel. |
| `--interface-size PCT` | Quanto sono grandi testo, pulsanti e pannelli: 90, 100, 110, 125 o 150. |
| `--density normal\|compact` | Quanto sono vicine le righe della barra laterale. |
| `--sidebar-side right\|left` | Da che lato della foto sta la barra laterale. |
| `--filmstrip-size PX` | Le immagini della [striscia](../darkroom/window.md#the-filmstrip) alte così (da 40 a 200 pixel). |
| `--assess` | Parte nella vista per valutare il colore. |
| `--frame PCT` | La larghezza della cornice di valutazione, da 1 a 20 % del lato corto. |
| `--history` | Apre la barra laterale sulla scheda Cronologia. |
| `--info` | Apre la barra laterale sulla scheda Info; nella Libreria, sulle Info della foto scelta. |
| `--open INSTANCE[,INSTANCE]` | Apre un modulo nella barra laterale, in primo piano (`exposure`, `exposure:sky`), e un secondo accanto. |
| `--shape N` | Con `--open`: la forma N (da 0) della maschera della prima istanza, da modificare sulla foto. |
| `--tool crop\|straighten` | Prende lo strumento di ritaglio o per raddrizzare su ogni foto aperta. |
| `--export` | Apre la [finestra di esportazione](../darkroom/export.md) sulla prima foto. |
| `--place FOLDER` | Aggiunge FOLDER alle [Cartelle](../library/folders.md#folders) della Libreria e la mostra. |
| `--timeline` | Apre la Libreria [per data](../library/timeline.md): le foto di tutte le tue Cartelle in ordine di tempo, divise in uscite. |
| `--library-view grid\|rows\|columns` | La [disposizione](../library/grid.md#three-layouts) della Libreria: riquadri tutti uguali, righe della stessa altezza (se non dici altro) o colonne della stessa larghezza. |
| `--no-names` | Le foto della Libreria senza i loro nomi. |
| `--folders tree\|pinned` | La scheda [Cartelle](../library/folders.md#folders) della Libreria come un albero (se non dici altro) o solo con le cartelle fissate. |
| `--filter LINE` | Restringe la Libreria come farebbe la sua [barra dei filtri](../library/filters.md); `LINE` come un filtro salvato, per esempio `"stars>=3 -rejected mode=high_res iso=..800 alpi"`. |
| `--memory MIB` | La memoria massima che i RAW tenuti aperti possono occupare insieme (1024 se non la indichi). |
| `--timings` | Registra ogni sviluppo e le sue fasi. |

Le opzioni date qui valgono solo per questa volta; ciò che cambi nelle Impostazioni resta (vedi [Impostazioni](../darkroom/settings.md)).

## Immagini della finestra

Per i test e la documentazione, queste scrivono un fotogramma in un PNG invece di aprire una finestra, disegnato sul processore:

| Opzione | Il fotogramma |
| --- | --- |
| `--png OUT` | La foto adattata, prima e dopo divisi a metà della foto (`--compare horizontal` in orizzontale, `--compare side_by_side` due foto), con le zone bruciate in vista; `--scope histogram\|waveform\|parade\|vectorscope` il grafico in cima alla barra laterale |
| `--png-plain OUT` | La foto adattata, nient'altro |
| `--png-100 OUT` | La foto al 100 % |
| `--png-library OUT` | La Libreria, quando tutte le miniature della sua cartella sono pronte (nessuna resta nella cache), con la prima foto scelta |
| `--png-viewer OUT` | La prima foto della Libreria mostrata in grande (Spazio), quando è pronta alla dimensione della vista; con `--info`, le sue Info accanto |
| `--png-compare OUT` | Le prime quattro foto della Libreria a confronto (Spazio con quelle selezionate) |
| `--png-filmstrip OUT` | La prima foto con sotto la [striscia](../darkroom/window.md#the-filmstrip), quando tutte le miniature della cartella della Libreria sono pronte |
| `--png-history OUT` | La foto com'era due modifiche fa, con il puntatore su quella modifica nella scheda [Cronologia](../editing/history.md) |
| `--png-report OUT` | La [segnalazione](../troubleshooting.md#reporting-a-bug) di una chiusura improvvisa, inventata |
| `--png-updates OUT` | La finestra degli [aggiornamenti](../darkroom/window.md#updates), che offre una versione inventata |
| `--png-menu OUT` | Le prime tre foto della Libreria selezionate, con il menu del clic destro aperto |
| `--png-rename OUT` | La finestra della Libreria per rinominare (F2) sulla prima foto |
| `--png-settings OUT` | La scheda Impostazioni, alla prima sezione o a `--section look\|darkroom\|library\|exports\|log` (nella lingua indicata da `--language`, inglese se non la indichi) |
| `--png-opening OUT` | La scheda dell'ultimo file mentre viene letto |
| `--png-cold OUT` | La scheda del primo file dalla sua miniatura, dopo che tutte le foto sono state lasciate andare |
| `--png-exports OUT` | La Libreria con delle esportazioni a metà (12 di 40, 2 non riuscite), il segno nella barra del titolo e il suo pannello aperto |
| `--png-export-batch OUT` | La finestra di esportazione sulle prime tre foto della Libreria |

`--tour MS` mostra a turno ogni scheda, due volte, a MS millisecondi l'una dall'altra, poi finisce (per misurare un passaggio).

`--drag MS` ingrandisce la prima foto al 100 % e muove la sua esposizione come un cursore tenuto premuto, un passo ogni MS millisecondi (40 passi), poi lascia e finisce; con `--timings` registra quanto presto si è visto ogni passo e quanto presto è arrivata la vista nitida dopo il rilascio. `--drag-sweep KEY=FROM..TO` muove un altro valore, per esempio `--drag-sweep agx.contrast=0..20`. Le modifiche
vengono scritte nel file accanto alla foto: usa una copia.
