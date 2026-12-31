# Filtrare e cercare

Come restringere la griglia per stelle, modalità, fotocamera, obiettivo, giorno, ISO, focale e
tag, o scrivendo quello che cerchi.

La **barra dei filtri**, sotto la riga in alto, restringe quello che vedi nella griglia. In una
cartella filtra le foto e lascia al loro posto le cartelle. Nella vista per data filtra le foto di
tutte le tue Cartelle, e le uscite in cui non resta nulla spariscono.

Ogni scelta ha sopra un numerino, che dice **quante foto vedresti con un clic**, tenendo conto delle
scelte già fatte. Quelle attive hanno un segno di spunta, il testo in grassetto e una linea
arancione sotto; con un altro clic le togli. Le scelte che non mostrerebbero nulla sono sbiadite, ma
si leggono lo stesso: il testo ha un contrasto di almeno 4,5:1 in tutti i temi, quello sbiadito di
3:1.

| Gruppo | Scelte |
|---|---|
| **Tipo** | **RAW**, **JPG**, **Altri** (PNG, TIFF, WebP) o **Tutti**. La riga compare solo quando le foto non sono tutte dello stesso tipo. Un RAW con il suo JPEG conta per entrambi. |
| **Stelle** | **Tutte**, poi cinque stelle: con un clic sulla terza vedi solo le foto con tre stelle (con un altro clic, di nuovo tutte). **o più**, lì accanto, include anche quelle con più stelle. Il numerino dopo le stelle conta le foto della stella sotto il puntatore, o di quella scelta. Seguono **Non scartate** e **Scartate**, **Modificate** e **Non modificate**. |
| **Modalità** | Le modalità della fotocamera: **Singola** (nessuna), **High Res**, **Live ND**, **HDR**, **Focus stacking**, **Bracketing**, **Raffica** (e **Altre** quando serve: live composite, live time, esposizione multipla). Se ne scegli più di una, vedi le foto che ne hanno almeno una. |
| **Fotocamera**, **Obiettivo** | Prima quelli più usati, con il modello della fotocamera (il nome completo è nel suggerimento); gli altri sono in un elenco dietro **+N**. |
| **Giorno** | Prima i giorni più recenti; gli altri sono dietro **+N**. |
| **ISO** | Tutte le sensibilità usate, dalla più bassa; se ne scegli più di una, vedi le foto di ciascuna. Le dieci più comuni sono in vista, le altre dietro **+N**. Un intervallo scritto a mano, o preso da un vecchio filtro salvato, compare come una scelta in più: con un clic lo togli. |
| **Focale** | Un istogramma con una barra per ogni lunghezza focale (se sono più di 16, alcune barre ne raccolgono più di una), alta in base alle foto che mostrerebbe. Le due maniglie sotto si agganciano ai bordi delle barre: trascina la più vicina, oppure usa `←` `→` per quella bassa e aggiungi `Maiusc` per quella alta. Con un doppio clic le riprendi tutte. Con un clic su una barra scegli solo quella, con un altro clic di nuovo tutte. Accanto trovi le focali scelte e quante foto mostrano. |
| **Tag** | I [tag](ratings.md#tags) delle foto, dal più usato; gli altri sono dietro **+N**. Se ne scegli più di uno, vedi le foto che ne hanno almeno uno. **Senza tag** mostra quelle che non ne hanno. La riga compare solo quando almeno una foto ha un tag. |

I gruppi si combinano: tre stelle con **o più** insieme a **Live ND** mostra le foto Live ND con
almeno tre stelle. Appena scegli un ISO o una focale, le foto di cui quel valore non è noto restano
fuori.

**Cercare.** Il campo in alto (`Ctrl+F`) cerca quello che scrivi nel nome della foto, nella
fotocamera, nell'obiettivo e nei tag. Puoi anche scrivere le scelte della barra a parole, e chiedere qualcosa
in più:

| Scrivi | Mostra |
|---|---|
| `alpi` | Le foto con *alpi* nel nome, nella fotocamera, nell'obiettivo o in un tag. |
| `camera:om` `lens:"12-40"` | Le foto la cui fotocamera, o il cui obiettivo, contiene quelle lettere (`camera="OM-1"`: proprio quel nome). |
| `iso>=3200` `focal<=50` `f<=4` | Confronti (`>=`, `<=`, `>`, `<`, `=`); `focal` è in millimetri, `f` è il diaframma. |
| `iso=200..800` `focal=12..` | Un intervallo; puoi lasciare fuori uno dei due estremi. |
| `type=raw` `type=jpg` `type=other` | Solo i RAW; solo i JPEG; solo PNG, TIFF e WebP. |
| `iso=200,400` | Una qualsiasi di quelle sensibilità. |
| `stars=3` `stars>=3` `stars=0` | Esattamente tre stelle; almeno tre; nessuna. |
| `day=2025-04-23` | Le foto scattate quel giorno. |
| `mode=high_res` | Quella modalità (`single`, `high_res`, `live_nd`, `hdr`, `focus_stack`, `bracket`, `burst`, `other`). |
| `tag:rosa` `tag="Monte Rosa"` | Le foto con un tag che contiene quelle lettere; proprio con quel tag. |
| `tagged` `-tagged` | Quelle con almeno un tag; quelle senza. |
| `edited` `rejected` | Le modificate, le scartate; con `-edited` e `-rejected` tutte le altre (un `-` davanti a una parola ne inverte il senso). |

`Invio` ti riporta alle foto. `Esc`, o la **×**, svuota il campo, e un secondo `Esc` ne esce.

**Filtri salvati.** Con **Salva…**, a destra della riga **Salvati**, conservi il filtro con un nome
a tua scelta. Da quel momento lo trovi in quella riga, a un clic di distanza, in grassetto quando è
in uso; con un clic destro lo elimini. I filtri salvati sono in `~/.local/share/bayerz/filters.txt`,
uno per riga: il nome, una tabulazione e il filtro scritto con le parole della tabella. **Azzera**
toglie tutte le scelte.

La barra sotto la griglia dice quante foto passano il filtro («12 di 118 foto»). **Filtri**, nella
riga in alto, nasconde la barra, e Bayerz se ne ricorda. Il filtro continua a funzionare anche con
la barra nascosta: la riga in alto dice quante scelte sono attive, con **Azzera** accanto. Le
cartelle che non sono tra le tue Cartelle non hanno un indice su cui filtrare, quindi prima
aggiungile. Quando chiudi Bayerz, il filtro non viene conservato.
