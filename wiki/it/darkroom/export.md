# Esportare una foto

Come salvare una foto finita in JPEG, TIFF, PNG o WebP, con la dimensione, il profilo colore, la
nitidezza e i metadati che vuoi, e con i preset per i casi più comuni.

Premi `Ctrl+E`, o scegli **Esporta…** nel menu a ingranaggio, per aprire la finestra di esportazione
sopra la camera oscura. Per chiuderla usa `Esc`, **Annulla** o un clic fuori. Quando premi
**Esporta** la finestra si chiude e la foto viene scritta in secondo piano. La barra sotto la foto
ti dice che la sta esportando, poi cosa ha scritto (dimensioni e peso) o perché non ci è riuscita.
Intanto puoi continuare a modificare: l'esportazione usa le modifiche com'erano quando hai premuto
il pulsante.

## Preset

Bayerz ne ha già quattro:

| Preset | Cosa scrive |
| --- | --- |
| Web 2048 | JPEG 90, sRGB, lato lungo di 2048 pixel, nitidezza per lo schermo, nome `{name}_web` |
| Instagram 4:5 | JPEG 90, sRGB, entro 1080 × 1350 pixel (una foto orizzontale resta orizzontale), nitidezza per lo schermo, nome `{name}_ig` |
| Dimensioni originali | JPEG 95, tutta la foto nel profilo colore scelto nelle Impostazioni, senza nitidezza |
| TIFF per la stampa | TIFF a 16 bit, tutta la foto nel profilo scelto nelle Impostazioni, nitidezza per la stampa, nome `{name}_print` |

Puoi partire da uno di questi, cambiare quello che vuoi e salvare il risultato come preset tuo: **+
Salva** ti chiede un nome (se usi quello di un preset esistente, lo sostituisci). I tuoi preset sono
elencati sotto **Tuoi**, e **Elimina** cancella quello scelto. Sono salvati in `export-presets.zon`,
nella cartella di Bayerz, insieme alle impostazioni dell'ultima esportazione, così la finestra si
riapre come l'hai lasciata.

## Dimensione

- **Lato lungo**: la misura del lato più lungo, in pixel.
- **Larghezza × altezza**: con la catena attiva scrivi un lato e l'altro segue le proporzioni della
  foto. Con la catena spenta la foto viene adattata entro entrambi i lati, sempre senza deformarsi.
- **Dimensioni originali**: la foto come l'hai sviluppata e ritagliata.
- **Percentuale**: una percentuale di ogni lato.

Le foto non vengono mai ingrandite. Per rimpicciolirne una, Bayerz fa la media dei pixel originali
coperti da ognuno di quelli nuovi. Poi **Nitidezza per** rende nitido il risultato alla dimensione
finale: Schermo per il dettaglio più fine, Stampa per circa 300 pixel per pollice (vedi
[Nitidezza](../modules/sharpen.md)).

## File e profilo colore

Il **JPEG** ha una **Qualità**, e 90 va bene per quasi tutte le foto. **TIFF** e **PNG** possono
essere a **8 bit** o a **16 bit**; se non scegli, il TIFF è a 16, e lo è anche il PNG in ProPhoto e
Rec. 2020.

Il **WebP** è sempre a 8 bit, fino a 16383 pixel per lato, e può essere di due tipi. **Senza
perdita** conserva gli stessi pixel di un PNG a 8 bit in un file più piccolo (circa un quarto in
meno sulle nostre foto a colori della OM-1). **Più leggero** ha una **Qualità**, come il JPEG, ed è
pensato per il web e per mandare le foto. Salva il colore a metà della risoluzione dell'immagine,
quindi le linee molto sottili di colore intenso risultano un po' più morbide. I preset salvati prima
che ci fosse questa scelta restano senza perdita.

Il **Profilo colore** è lo spazio colore in cui viene scritta l'immagine, e il profilo viene incluso
nel file. La prima scelta è quella che hai fatto nelle [Impostazioni](settings.md). Seguono sRGB
(per gli schermi e il web), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 e CMYK per la
stampa tipografica su carta patinata (solo con TIFF o JPEG, perché PNG e WebP non supportano il
CMYK). Per saperne di più su ognuno c'è la pagina
[render](../command-line/render.md#output-colour-spaces) della riga di comando.

## Metadati

Ci sono tre interruttori:

- **Dati di scatto**: fotocamera, obiettivo, proprietario, data ed esposizione.
- **Posizione**: dove è stata scattata la foto. È spento finché non lo accendi tu, perché una foto
  condivisa con la sua posizione rivela dov'eri.
- **Indica "Bayerz" come software**: il nome e la versione di Bayerz, come software utilizzato.

Se li spegni tutti e tre, il file non contiene nessun metadato.

## Nome e cartella

**Nome** è il nome del file, senza estensione. Puoi usare `{name}` per il nome del RAW, `{variant}`
per la [variante](../editing/variants.md) che stai esportando e `{date}` per il giorno dello scatto
(2026-12-01). Sono ammesse le lettere di qualsiasi alfabeto, accenti compresi. I caratteri che
trasformerebbero il nome in un percorso (`/`, `:`) diventano `_`, e quelli invisibili che farebbero
apparire il nome diverso da com'è scritto vengono tolti.

**Cartella** decide dove va il file. Se la lasci vuota, finisce accanto al RAW. Se scrivi il nome di
una cartella (`export`), va in quella cartella accanto al RAW, che viene creata se non c'è. Se
scrivi un percorso completo (`/home/me/Pictures`, o `~/Pictures`), va lì. Il menu accanto al campo
propone i posti più comuni (la cartella delle immagini è quella impostata nel tuo desktop, come
`~/Immagini`, o altrimenti `~/Pictures`), e la riga sotto mostra dove andrà il file.

Un'esportazione non sovrascrive mai un file: se il nome è già usato, Bayerz aggiunge `_2`, `_3` e
così via. Prima che tu prema **Esporta**, la riga in fondo alla finestra mostra le dimensioni, il
formato, il profilo e il nome del file.

## Esportare dalla Libreria

Seleziona delle foto nella Libreria (con un clic, con `Ctrl` e `Maiusc`, con `Ctrl+A`, o da una
galleria), poi premi `Ctrl+E`, scegli **Esporta…** nel menu a ingranaggio, oppure fai clic destro su
una di loro e scegli **Esporta 12 foto…**. Si apre la stessa finestra, con il numero delle foto al
posto delle dimensioni. Ogni foto viene esportata con le modifiche salvate (il suo file delle
modifiche, nella variante che mostra) e mantiene le sue proporzioni, quindi orizzontali e verticali
avranno tutte il lato lungo che hai scelto. Se una serie è chiusa, vengono esportati tutti i suoi
scatti.

Quando premi **Esporta** la finestra si chiude, e le foto vengono scritte in secondo piano, una alla
volta, mentre tu continui a lavorare. Le miniature in attesa mostrano una freccia che esce da un
vassoio. La barra del titolo indica a che punto è l'esportazione, a parole e con una linea sottile
sotto:

| Cosa leggi | Cosa significa |
| --- | --- |
| Esportazione 12/40 | 12 foto finite su 40 |
| In attesa 12/40 | La camera oscura sta sviluppando o leggendo una foto, e le esportazioni aspettano che finisca |
| In pausa 12/40 | Le hai messe in pausa |
| Esportate 40 · 2 non riuscite | Tutto finito, ma 2 foto non è stato possibile scriverle |

Fai clic lì, o premi `Ctrl+Maiusc+E`, per aprire il pannello delle esportazioni. Mostra la foto in
corso, quante ne restano e l'ultima cartella usata, con **Metti in pausa** (o **Riprendi**),
**Annulla le altre** e **Apri la cartella** (che mostra nel tuo gestore dei file l'ultimo file
scritto). Le foto non riuscite sono elencate con il motivo (il file non si può leggere, non c'è più,
il disco è pieno…), e quando le esportazioni sono finite **Svuota** le toglie dall'elenco. Alla
fine la barra in basso ti dice quante foto sono state scritte e dove, e dopo qualche secondo
l'indicazione nella barra del titolo sparisce.

> [!NOTE]
> Se esci mentre ci sono foto in attesa, Bayerz ti chiede cosa fare. **Attendi e poi esci** lo
> chiude dopo che è stata scritta l'ultima. **Esci ora** finisce la foto in corso e tiene le altre
> per il prossimo avvio (sono elencate in `export-queue.txt`, nella cartella dei dati di Bayerz).
> **Resta** torna indietro. Se esci una seconda volta, Bayerz si chiude subito. Se hai due finestre
> aperte, ognuna ha le sue esportazioni, e quelle che una lascia in sospeso quando si chiude le
> riprende la prossima che si avvia.

## Dalla riga di comando

`bayerz render photo.ORF -o out.jpg --export-preset web` usa gli stessi preset: `web`, `instagram`,
`full`, `print`, oppure uno dei tuoi, con il suo nome. Vedi [render](../command-line/render.md).
