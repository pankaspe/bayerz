# Esportare una foto

La finestra di esportazione scrive la foto mostrata come JPEG, TIFF, PNG o WebP: dimensione, file, profilo colore, nitidezza, metadati, nome e cartella, con dei preset per i casi più comuni.

Si apre con `Ctrl+E`, o con **Esporta…** nel menu a ingranaggio. Sta sopra la camera oscura; `Esc`, **Annulla** o un clic fuori la chiudono. **Esporta** la chiude e la foto viene scritta in secondo piano: la barra sotto la foto dice che la sta esportando, poi che cosa è stato scritto (dimensioni e peso) o perché non è stato possibile. Intanto puoi continuare a modificare; l'esportazione usa le modifiche com'erano quando hai premuto il pulsante.

## Preset

Quattro sono già in Bayerz:

| Preset | Che cosa scrive |
| --- | --- |
| Web 2048 | JPEG 90, sRGB, lato più lungo di 2048 pixel, nitidezza per lo schermo, nome `{name}_web` |
| Instagram 4:5 | JPEG 90, sRGB, entro 1080 × 1350 pixel (una foto orizzontale resta orizzontale), nitidezza per lo schermo, nome `{name}_ig` |
| Dimensione piena | JPEG 95, tutta la foto nel profilo colore indicato nelle Impostazioni, senza nitidezza |
| TIFF per la stampa | TIFF a 16 bit, tutta la foto nel profilo indicato nelle Impostazioni, nitidezza per la stampa, nome `{name}_print` |

Cambia qualcosa e il preset diventa tuo, da conservare: **+ Salva** chiede un nome e salva le impostazioni con quello (lo stesso nome un'altra volta lo sostituisce). I preset salvati sono elencati sotto **Tuoi**; **Elimina** dimentica quello scelto. Stanno in `export-presets.zon` nella cartella di Bayerz, con le impostazioni dell'ultima esportazione, così la finestra si riapre come l'hai lasciata.

## Dimensione

- **Lato lungo**: il lato più lungo, in pixel.
- **Larghezza × altezza**: con la catena attiva, scrivi un lato e l'altro segue la forma della foto; con la catena spenta, la foto sta dentro entrambi i lati e mantiene la sua forma.
- **Dimensione piena**: la foto come è stata sviluppata e ritagliata.
- **Percento**: una parte di ogni lato.

Una foto non viene mai ingrandita. La dimensione si ottiene facendo la media dei pixel che ognuno dei nuovi copre, poi **Nitidezza per** rende nitido il risultato alla sua dimensione: Schermo per il dettaglio più fine, Stampa per circa 300 pixel per pollice (vedi [Nitidezza](../modules/sharpen.md)).

## File e profilo colore

Il JPEG ha una **Qualità** (90 va bene quasi sempre); TIFF e PNG hanno **8 bit** o **16 bit** (il TIFF è a 16 bit se non scegli, il PNG a 16 in ProPhoto e Rec. 2020). Il WebP è sempre a 8 bit, fino a 16383 pixel per lato, e può essere di due tipi. **Senza perdita**: gli stessi pixel di un PNG a 8 bit in un file più piccolo (circa un quarto in meno sulle nostre foto OM-1 a colori). **Più leggero**: con una **Qualità**, come il JPEG, per il web e per mandare le foto; il colore viene tenuto a metà della misura dell'immagine, quindi le linee molto sottili di colore forte si ammorbidiscono un po'. Un preset salvato prima di questa scelta resta senza perdita. Il **Profilo colore** è lo spazio in cui viene scritta l'immagine, con il suo profilo incluso: la prima scelta è quella indicata nelle Impostazioni ([Impostazioni](settings.md)), poi sRGB (per gli schermi e il web), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 e CMYK per la stampa tipografica su carta patinata (solo TIFF o JPEG: PNG e WebP non contengono CMYK). La pagina [render](../command-line/render.md#output-colour-spaces) della riga di comando dice di più su ognuno.

## Metadati

Tre interruttori: **Dati di scatto** (fotocamera, obiettivo, proprietario, data ed esposizione), **Posizione** (dove è stata scattata la foto, spento se non lo accendi: una foto condivisa con la sua posizione dice dov'eri) e **Firmata** con il nome e la versione di Bayerz come software. Con tutti e tre spenti non viene scritto nessun metadato.

## Nome e cartella

**Nome** è il nome del file senza estensione: `{name}` è il nome del RAW, `{variant}` la [variante](../editing/variants.md) esportata, `{date}` il giorno in cui la foto è stata scattata (2026-12-01). I nomi possono contenere qualunque lettera (accentata, di qualunque alfabeto); in un nome che sarebbe un percorso (`/`, `:`) quei caratteri diventano `_`. I caratteri invisibili che mostrerebbero un nome in un ordine diverso da quello in cui è scritto vengono tolti.

**Cartella** vuota scrive accanto al RAW; il nome di una cartella (`export`) scrive in quella cartella accanto al RAW, creata se manca; un percorso completo (`/home/me/Pictures`, o `~/Pictures`) scrive lì. Il menu accanto propone quelle più comuni (la tua cartella delle immagini è quella che indica il tuo desktop, come `~/Immagini`, altrimenti `~/Pictures`), e la riga sotto dice dove va il file.

Un'esportazione non sovrascrive mai un file: se il nome è già usato vengono aggiunti `_2`, `_3` e così via. La riga in fondo alla finestra dice le dimensioni, il formato, il profilo e il nome del file prima che tu prema **Esporta**.

## Esportare dalla Libreria

Seleziona delle foto nella Libreria (un clic, clic con `Ctrl` e `Maiusc`, `Ctrl+A`, o le foto di una galleria) e premi `Ctrl+E`, scegli **Esporta…** nel menu a ingranaggio, o fai clic destro su una di loro e scegli **Esporta 12 foto…**. Si apre la stessa finestra, che dice quante foto scriverà invece delle loro dimensioni: ogni foto viene scritta con le modifiche salvate accanto a lei (il suo file delle modifiche, la variante che mostra) e mantiene le sue proporzioni, quindi una orizzontale e una verticale avranno entrambe il lato lungo che hai scelto. Una serie chiusa esporta tutti i suoi scatti.

**Esporta** chiude subito la finestra e le foto vengono scritte in secondo piano, una alla volta, mentre continui. Una miniatura in attesa di esportazione mostra una freccia che esce da un vassoio. Nella barra del titolo, un segno dice a che punto sono, a parole e con una linea sottile sotto:

| Il segno dice | Significa |
| --- | --- |
| Esportazione 12/40 | 12 foto finite su 40 |
| In attesa 12/40 | La camera oscura sta sviluppando o leggendo una foto: le esportazioni la aspettano |
| In pausa 12/40 | Le hai messe in pausa |
| Esportate 40 · 2 non riuscite | Tutto finito; 2 non è stato possibile scriverle |

Un clic sul segno, o `Ctrl+Maiusc+E`, apre il suo pannello: la foto in corso, quante ne restano, l'ultima cartella in cui ha scritto, **Metti in pausa** (o **Riprendi**), **Annulla le restanti**, **Apri la cartella** (mostra nel tuo gestore file l'ultimo file scritto) e, se qualcuna non è riuscita, ognuna con il suo motivo (il file non si può leggere, non c'è più, il disco è pieno…). **Pulisci** le dimentica quando le esportazioni sono finite. Alla fine la barra in basso dice quante ne sono state scritte e dove, e il segno resta qualche secondo.

> [!NOTE]
> Se esci mentre ci sono foto in attesa, Bayerz chiede che cosa fare: **Aspetta e poi esci** chiude Bayerz quando l'ultima è scritta, **Esci ora** finisce la foto in corso e tiene il resto per il prossimo avvio (sono elencate in `export-queue.txt` nella cartella dei dati di Bayerz), **Resta** torna indietro. Uscire una seconda volta esce subito. Con due finestre aperte ognuna ha le sue esportazioni; ciò che una finestra chiusa ha lasciato lo riprende la prossima che si avvia.

## Dalla riga di comando

`bayerz render photo.ORF -o out.jpg --export-preset web` usa gli stessi preset (`web`, `instagram`, `full`, `print`, o uno salvato da te, con il suo nome). Vedi [render](../command-line/render.md).
