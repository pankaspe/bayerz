# Filtrare e cercare

Restringere la griglia per stelle, modalità, fotocamera, obiettivo, giorno, ISO e focale, o scrivendo.

La **barra dei filtri**, sotto la riga in alto e sullo stesso grigio della barra laterale, come un pannello
abbassato sopra le foto, restringe ciò che la griglia mostra: in una cartella le sue foto (le cartelle
restano sempre); per data le foto di tutte le tue Cartelle, senza le uscite in cui non ne resta nessuna.
Ogni scelta è una parola su un piccolo sfondo, con sopra un numerino: **quante foto mostrerebbe un clic**,
lasciando le altre scelte come sono. Una scelta fatta ha un segno di spunta, il testo in grassetto e una
riga arancione sotto; le scelte che non hanno niente da mostrare sono sbiadite, in un grigio più spento su
uno sfondo più tenue. Un altro clic su una scelta la toglie. Ogni parola si legge con un contrasto di almeno
4,5:1 in tutti i temi (quelle sbiadite 3:1).

| Gruppo | Scelte |
|---|---|
| **Tipo** | **RAW**, **JPG**, **Altri** (PNG, TIFF, WebP) o **Tutti**. La riga c'è solo quando le foto non sono tutte dello stesso tipo. Un RAW con il suo JPEG è di entrambi. |
| **Stelle** | **Tutte**, poi cinque stelle: fai clic sulla terza e si vedono solo le foto con tre stelle (di nuovo: tutte). **e più**, accanto, mostra le foto con quelle stelle o di più. Il numerino dopo le stelle conta le foto della stella sotto il puntatore, o di quella scelta. Poi **Non scartate** e **Scartate**, **Modificate** e **Non modificate**. |
| **Modo** | Le modalità della fotocamera: **Singola** (nessuna), **High Res**, **Live ND**, **HDR**, **Focus stacking**, **Bracketing**, **Raffica** (e **Altro** quando ce ne sono: live composite, live time, esposizione multipla). Più scelte insieme mostrano le foto di una qualsiasi. |
| **Fotocamera**, **Obiettivo** | Prima i più usati, ogni fotocamera con il suo modello (il nome completo è nel suggerimento); gli altri dietro **+N**, in un elenco. |
| **Giorno** | Prima i giorni più recenti; gli altri dietro **+N**. |
| **ISO** | Tutte le sensibilità delle foto, dalla più bassa; più scelte insieme mostrano le foto a una qualsiasi. Si vedono le dieci più comuni, le altre dietro **+N**. Un intervallo scritto, o di un filtro salvato più vecchio, compare come una scelta in più: un clic lo toglie. |
| **Focale** | Un istogramma: una barra per ogni lunghezza focale (quando sono più di 16 più focali condividono una barra), alta quanto le foto che mostrerebbe. Due maniglie, sotto, si fermano ai bordi delle barre: trascina la più vicina; `←` `→` muovono quella bassa, con `Maiusc` quella alta; un doppio clic le prende tutte. Un clic su una barra prende solo quella, un secondo clic di nuovo tutte. Accanto, le focali scelte e quante foto mostrano. |

I gruppi si sommano: tre stelle con **e più** e **Live ND** mostra le foto Live ND con tre stelle o più.
Le foto di cui non si conosce l'ISO o la focale sono escluse appena scegli un ISO o una focale.

**Cercare.** Il campo in alto (`Ctrl+F`) cerca le parole scritte nel nome della foto, nella fotocamera e
nell'obiettivo. Accetta anche le scelte della barra scritte a parole, e altro:

| Scrivi | Mostra |
|---|---|
| `alpi` | Le foto con *alpi* nel nome, nella fotocamera o nell'obiettivo. |
| `camera:om` `lens:"12-40"` | La fotocamera o l'obiettivo contiene quelle lettere (`camera="OM-1"`: esattamente quello). |
| `iso>=3200` `focal<=50` `f<=4` | Confronti (`>=`, `<=`, `>`, `<`, `=`); `focal` in millimetri, `f` il diaframma. |
| `iso=200..800` `focal=12..` | Un intervallo; un estremo si può omettere. |
| `type=raw` `type=jpg` `type=other` | Solo i RAW; solo i JPEG; solo PNG, TIFF e WebP. |
| `iso=200,400` | Una qualsiasi di quelle sensibilità. |
| `stars=3` `stars>=3` `stars=0` | Esattamente tre stelle; almeno tre; nessuna. |
| `day=2025-04-23` | Scattate quel giorno. |
| `mode=high_res` | Quella modalità (`single`, `high_res`, `live_nd`, `hdr`, `focus_stack`, `bracket`, `burst`, `other`). |
| `edited` `rejected` | Modificate, scartate; `-edited`, `-rejected` le altre (un `-` davanti a una parola la rovescia). |

`Invio` torna alle foto; `Esc`, o la **×**, svuota il campo, e un altro `Esc` ne esce.

**Filtri salvati.** **Salva…**, a destra della riga **Salvati**, conserva il filtro con un nome che scrivi
tu; da lì resta in quella riga, a un clic di distanza (in grassetto mentre è il filtro in uso). Un clic
destro lo toglie. Sono in `~/.local/share/bayerz/filters.txt`, uno per riga: il nome, una tabulazione, il
filtro nelle parole qui sopra. **Azzera** toglie tutte le scelte.

La barra sotto la griglia dice quante foto passano il filtro («12 di 118 foto»). **Filtri**, in alto,
nasconde la barra (e Bayerz se lo ricorda); il filtro continua a funzionare, e la riga in alto dice quante
scelte restringono, con **Azzera** accanto. Una cartella fuori dalle tue Cartelle non ha un indice su cui
filtrare: prima aggiungila a Cartelle. Il filtro non resta quando Bayerz si chiude.
