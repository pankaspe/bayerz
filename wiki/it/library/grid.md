# La griglia

Come sono disposte le foto, e come si selezionano e si trascinano.

La Libreria assomiglia alla camera oscura. Le foto sono appoggiate sullo stesso **grigio 18 %** (o
sullo sfondo che hai scelto nelle [Impostazioni](../darkroom/settings.md)), con il nome centrato
sotto, e anche la barra in basso è quella della camera oscura.

La riga sopra la griglia ti dice cosa stai guardando. Per **Tutte le foto** indica il numero delle
uscite; per una cartella mostra il percorso, da quella che hai in Cartelle fino a quella aperta, che
è in grassetto. Ogni cartella del percorso è un collegamento, e **↑ Su** (o `Backspace`) porta a
quella superiore. Sulla stessa riga trovi:

- una **(i)**, con un suggerimento che spiega clic e tasti;
- **Apri cartella…**, per mostrare una cartella qualsiasi, e **Aggiungi a Cartelle**, se quella
  cartella non è ancora tra le tue;
- il [campo di ricerca](filters.md) (`Ctrl+F`);
- **Filtri** e **Barra laterale**, che mostrano o nascondono la barra dei filtri e quella laterale,
  e hanno un segno di spunta quando sono attivi.

In una finestra stretta dei pulsanti restano solo le icone. Per aprire singole foto usa `Ctrl+O` o
**Apri foto…** nel menu a ingranaggio.

Una cartella mostra prima le cartelle che contiene, poi le foto. Con un doppio clic su una foto (o
con `Invio`) la apri in una scheda, o passi alla sua scheda se è già aperta; con un doppio clic su
una cartella ci entri, e con **↑** torni indietro. Nella camera oscura la [striscia delle
foto](../darkroom/window.md#the-filmstrip) e `←` `→` scorrono le stesse foto, nello stesso ordine
che vedi qui. La scheda della Libreria (o `Ctrl+1`) ti riporta alla griglia e lascia aperta la foto.

## Tre disposizioni

I primi tre pulsanti della barra scelgono la disposizione, che Bayerz ricorda:

| Pulsante | Disposizione |
|---|---|
| Quattro quadrati | **Griglia**: ogni foto sta intera in una cella, e le celle sono tutte uguali. |
| Due righe di riquadri | **Righe** (quella predefinita): ogni foto mantiene la sua forma, affiancata alle altre in righe della stessa altezza, larghe quanto la finestra. Le verticali occupano meno spazio, le panoramiche di più, e nulla viene ritagliato. |
| Due colonne di riquadri | **Colonne**: ogni foto mantiene la sua forma, in colonne della stessa larghezza, e va a finire nella colonna più corta. |

Nelle righe e nelle colonne le foto restano nell'ordine in cui le hai scattate, e lo seguono anche i
tasti e gli intervalli con **Maiusc**. `←` e `→` passano alla foto precedente e alla successiva, `↑`
e `↓` a quella sopra o sotto (nelle righe la più vicina in orizzontale, nelle colonne quella della
stessa colonna). Bayerz conosce la forma di una foto quando ne ha la miniatura; prima di allora le
dà quella più comune tra le altre.

Il quarto pulsante mostra o nasconde i **nomi** sotto le foto.

## La barra

A sinistra trovi le disposizioni, i nomi, il numero di foto e cartelle e quante ne hai selezionate.
Al centro ci sono i dati di scatto della foto sotto il puntatore (o di quella scelta), presi
dall'indice: `_7230018.ORF · OM-1 · M.12-100mm F4.0 · 35 mm · f/8 · 1/800 s · ISO 200`. A destra
vedi la copia o lo spostamento in corso, a che punto sono le miniature (una barra, con il
suggerimento «Creazione delle miniature: 120 di 500») e la **dimensione delle miniature**.

Quando scorri le foto per data, l'**intestazione** dell'uscita corrente resta in cima finché non
arriva la successiva.

Le miniature sono **sviluppate da Bayerz**. Ogni foto viene sviluppata in piccolo con le tue
modifiche, o con il punto di partenza neutro se non ne ha, quindi nella griglia vedi quello che
troverai nella camera oscura. Avviene tutto in secondo piano, a partire dalle foto sullo schermo:

1. Se la miniatura era già stata fatta, arriva subito dalla cache (163 foto in meno di un quinto di
   secondo).
2. Altrimenti, entro un secondo o due, vedi l'**anteprima della fotocamera** (il JPEG contenuto nel
   RAW), con una piccola **fotocamera** nell'angolo.
3. Poi Bayerz sviluppa la foto e sostituisce l'anteprima. La barra a destra, sotto la griglia,
   mostra a che punto è (il suggerimento dice «Creazione delle miniature: 120 di 500»). Sul computer di
   riferimento una foto da 20 megapixel della OM-1 richiede circa un nono di secondo, cioè 500 foto
   in un minuto.

Mentre la camera oscura lavora su una foto la Libreria aspetta, così non la rallenta mai.

I segni sulle miniature sono forme e non si affidano mai al solo colore; ognuno ha un suggerimento
che lo spiega:

| Segno | Significato |
|---|---|
| Due cursori, in alto a destra | La foto è stata modificata (ha un file delle modifiche). |
| Una fotocamera, in alto a sinistra | È l'anteprima della fotocamera, in attesa di quella di Bayerz. |
| Un riquadro barrato | Bayerz non riesce a leggere questo file. |
| Foto attenuata | Il suo disco non è collegato: vedi la miniatura fatta in precedenza. |
| Stelle su un'etichetta scura, in basso a sinistra | La sua [valutazione](ratings.md#rating-photos), da 1 a 5 stelle, nel colore d'accento. |
| Un cerchio barrato, in basso a destra, e foto attenuata | Scartata. |
| Altre carte dietro, un numero in alto a destra | Una [serie](ratings.md#series) chiusa in una sola foto. |
| `1/5`, in alto a sinistra, sotto una linea arancione | Uno scatto di una [serie](ratings.md#series) aperta. |

Se modifichi una foto e torni alla Libreria, la sua miniatura viene rifatta con le nuove modifiche.

## La cache

Le miniature si trovano in `~/.cache/bayerz/thumbs` (o sotto `$XDG_CACHE_HOME`), in un file per
foto, di circa un terzo di megabyte. Bayerz le riconosce dalla dimensione della foto e dai suoi
primi byte, quindi una foto conserva la sua miniatura anche se la sposti in un'altra cartella o ne
scolleghi il disco. Puoi eliminare la cartella quando vuoi, perché le miniature vengono rifatte
all'occorrenza.

## Solo le anteprime della fotocamera

Se il tuo computer è lento, scegli **Impostazioni → Miniature della Libreria → Anteprime della
fotocamera**. La Libreria mostrerà i JPEG della fotocamera senza sviluppare nulla: è più rapido, ma
vedrai lo stile della fotocamera e non le tue modifiche. Se non cambi questa opzione, vedi le
miniature di Bayerz.

## La dimensione delle miniature

Il cursore **Dimensione delle miniature**, a destra nella barra, regola quanto sono grandi le miniature e
quindi quante ne stanno in una riga. Nella griglia vanno da 96 a 320 pixel di larghezza; nelle altre
due disposizioni il cursore regola l'altezza delle righe o la larghezza delle colonne. Puoi usare
anche `Ctrl+=` e `Ctrl+-`, `Ctrl` con la rotella del mouse o un pizzico sul touchpad: la foto sotto
il puntatore resta al suo posto. Bayerz ricorda la dimensione scelta.

## Selezionare le foto

Si seleziona come in un gestore dei file:

- Con un **clic** selezioni una foto o una cartella, con **Ctrl+clic** ne aggiungi una o la togli,
  con **Maiusc+clic** selezioni tutto dall'ultima cliccata a questa (con **Ctrl+Maiusc+clic**
  aggiungi l'intervallo alla selezione).
- **Trascinando un rettangolo** da un punto vuoto, tra le miniature o dopo di esse, selezioni tutto
  quello che tocca. Tieni premuto `Ctrl` o `Maiusc` quando cominci, se vuoi aggiungere alla
  selezione. Se superi il bordo in alto o in basso, la griglia scorre.
- Con un clic in un punto vuoto, o con `Esc`, annulli la selezione.
- Con `Ctrl+A` selezioni tutto il contenuto della cartella.

La barra sotto la griglia dice quante foto sono selezionate. **`Invio` apre tutte le foto
selezionate**, ognuna nella sua scheda, e salta le eventuali cartelle.

## Trascinare le foto

Premi su una foto e trascinala. Si spostano con lei anche le altre foto selezionate, e un'etichetta
accanto al puntatore ti dice quante sono e cosa succede se le lasci in quel punto.

- **Su una cartella**, nella scheda **Cartelle** o nella griglia, le foto vengono **spostate**,
  oppure **copiate** se tieni premuto `Ctrl`. È come usare [Sposta in una cartella…](files.md): le
  modifiche le seguono e nulla viene sovrascritto.
- **Su una galleria**, o su **Segnate**, le foto vengono aggiunte lì, e i file restano dove sono.
- Se ti fermi su una cartella chiusa, si apre; se ti fermi sulla scheda **Cartelle** o **Gallerie**,
  passa in primo piano. Vicino al bordo in alto o in basso l'elenco scorre.
- Per rinunciare, premi `Esc` o lascia le foto in qualsiasi altro punto.
