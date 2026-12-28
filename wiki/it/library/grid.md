# La griglia

Come vengono mostrate, selezionate e trascinate le foto.

La Libreria ha lo stesso aspetto della camera oscura: le foto stanno sullo stesso **grigio 18 %** (o sullo
sfondo scelto nelle [Impostazioni](../darkroom/settings.md)), con i nomi chiari e centrati sotto, e la barra
più in basso è quella della camera oscura. Sopra la griglia, una riga dice che cosa è mostrato: **Tutte le
foto** e quante uscite, oppure la cartella come percorso fatto di link: **↑ Su** va alla cartella superiore
(`Backspace`), poi ogni cartella del percorso, da quella di Cartelle che la contiene, è a un clic di distanza;
l'ultima, quella mostrata, è in grassetto. Poi una **(i)** il cui suggerimento spiega clic e tasti, **Apri
cartella…** per mostrare una cartella qualsiasi, **Aggiungi a Cartelle** per una che non c'è ancora, il
[campo di ricerca](filters.md) (`Ctrl+F`), **Filtri**, che mostra o nasconde la barra dei filtri, e **Barra
laterale**: questi due hanno un segno di spunta mentre sono attivi. In una finestra stretta i pulsanti tengono
solo le icone. Le singole foto si aprono con `Ctrl+O` o **Apri foto…** nel menu a ingranaggio.

La cartella mostrata elenca prima le sue cartelle, poi le sue foto. Un doppio clic su una foto (o `Invio`) la
apre in una scheda, o mostra la sua scheda se è già aperta; un doppio clic su una cartella ci entra, **↑** torna
indietro. Nella camera oscura, la [striscia delle foto](../darkroom/window.md#the-filmstrip) e `←` `→` scorrono
le foto della Libreria come sono mostrate qui; la scheda della Libreria (o `Ctrl+1`) ci torna lasciando aperta
la foto.

## Tre disposizioni

I primi tre pulsanti della barra dispongono le foto in tre modi; la scelta viene ricordata:

| Pulsante | Disposizione |
|---|---|
| Quattro quadrati | **Griglia**: ogni foto in una cella della stessa misura, adattata al suo interno. |
| Due righe di riquadri | **Righe** (la scelta iniziale): ogni foto nella sua forma, una accanto all'altra in righe della stessa altezza, ognuna larga quanto la finestra. Le verticali occupano meno spazio, le panoramiche di più; niente viene ritagliato. |
| Due colonne di riquadri | **Colonne**: ogni foto nella sua forma, in colonne della stessa larghezza; ogni foto va nella colonna più corta. |

Nelle righe e nelle colonne le foto restano nell'ordine in cui sono state scattate, quindi i tasti e gli
intervalli con **Maiusc** lo seguono: `←` e `→` vanno alla foto prima e a quella dopo, `↑` e `↓` alla foto
sopra o sotto (nelle righe la più vicina in orizzontale, nelle colonne quella della stessa colonna). La forma
di una foto arriva con la sua miniatura; finché non è nota, prende quella che hanno quasi tutte le altre.

Il quarto pulsante mostra o nasconde i **nomi** sotto le foto.

## La barra

A sinistra: le disposizioni, i nomi, quante foto e cartelle ci sono e quante sono selezionate. Al centro: la
foto sotto il puntatore (o quella scelta) con i suoi dati di scatto, come li conosce l'indice: `_7230018.ORF ·
OM-1 · M.12-100mm F4.0 · 35 mm · f/8 · 1/800 s · ISO 200`. A destra: una copia o uno spostamento in corso, a che
punto sono le miniature (una barra; il suo suggerimento dice «Preparo le anteprime, 120 di 500») e la
**dimensione delle miniature**.

Per data, l'uscita in cima tiene visibile la sua **intestazione** mentre la scorri, finché quella dopo non la
spinge via.

Le miniature sono **immagini di Bayerz**: ogni foto viene sviluppata in piccolo con le sue modifiche, o con il
punto di partenza neutro quando non ne ha, così la griglia mostra ciò che mostrerà la camera oscura. Vengono
fatte in secondo piano, prima quelle delle foto sullo schermo:

1. Una miniatura già fatta torna subito dalla cache (163 foto in meno di un quinto di secondo).
2. Altrimenti, entro un secondo o due, al suo posto c'è l'**anteprima della fotocamera** (il JPEG dentro il
   RAW), riconoscibile da una piccola **fotocamera** nell'angolo.
3. Poi Bayerz sviluppa in piccolo ogni foto e l'anteprima della fotocamera lascia il posto. Una barra, a destra
   nella barra sotto la griglia, dice a che punto è (il suo suggerimento: «Preparo le anteprime, 120 di 500»).
   Sul computer di riferimento una foto da 20 megapixel della OM-1 richiede circa un nono di secondo: 500 foto
   in un minuto.

Mentre la camera oscura lavora su una foto la Libreria aspetta, così la camera oscura non rallenta mai per
colpa sua.

I segni su una miniatura sono forme, mai solo un colore, e ognuno è spiegato dal suo suggerimento:

| Segno | Significa |
|---|---|
| Due cursori, in alto a destra | La foto ha delle modifiche (un file delle modifiche). |
| Una fotocamera, in alto a sinistra | L'anteprima della fotocamera, finché non è pronta quella di Bayerz. |
| Un riquadro barrato | Bayerz non riesce a leggere questo file. |
| Attenuata | Il suo disco non è collegato: si vede la miniatura fatta in precedenza. |
| Stelle su un'etichetta scura, in basso a sinistra | La sua [valutazione](ratings.md#rating-photos): da 1 a 5 stelle, nel colore d'accento. |
| Un cerchio barrato, in basso a destra, e attenuata | Scartata. |
| Altre carte dietro, un numero in alto a destra | Una [serie](ratings.md#series) chiusa in una sola foto. |
| `1/5`, in alto a sinistra, sotto una linea arancione | Uno scatto di una [serie](ratings.md#series) aperta. |

Quando modifichi una foto e torni alla Libreria, la sua miniatura viene rifatta con le nuove modifiche.

## La cache

Le miniature sono in `~/.cache/bayerz/thumbs` (o sotto `$XDG_CACHE_HOME`), un file per foto, circa un terzo di
megabyte l'uno. Si ritrovano grazie alla dimensione della foto e ai suoi primi byte, quindi una foto spostata
in un'altra cartella tiene la sua miniatura, e così le foto di un disco scollegato. La cartella si può
eliminare in qualunque momento: le miniature vengono rifatte quando servono.

## Solo le anteprime della fotocamera

**Impostazioni → Miniature della Libreria → Anteprime della fotocamera** mostra i JPEG della fotocamera e non
sviluppa niente: più rapido su un computer lento, ma mostrano lo stile della fotocamera, non le tue modifiche.
La scelta iniziale sono le miniature di Bayerz.

## La dimensione delle miniature

Il cursore **Dimensione miniature**, a destra nella barra, le rende più grandi o più piccole (da 96 a 320 pixel
di larghezza nella griglia; nelle righe e nelle colonne seguono l'altezza delle prime e la larghezza delle
seconde), e quindi cambia quante ne stanno in una riga; lo stesso fanno `Ctrl+=` e `Ctrl+-`, `Ctrl` con la
rotella del mouse e un pizzico sul touchpad (la foto sotto il puntatore resta lì). La dimensione viene
ricordata.

## Selezionare le foto

La griglia seleziona come un gestore file:

- **Un clic** seleziona una foto o una cartella; **Ctrl+clic** ne aggiunge una, o la toglie; **Maiusc+clic**
  le seleziona tutte dall'ultima cliccata a questa (**Ctrl+Maiusc+clic** aggiunge quell'intervallo a ciò che è
  già selezionato).
- **Un rettangolo**: premi sullo spazio vuoto tra le miniature o dopo di esse e trascina; ciò che tocca viene
  selezionato. Tieni premuto `Ctrl` o `Maiusc` all'inizio per aggiungere alla selezione. Se trascini oltre il
  bordo alto o basso, la griglia scorre.
- Un clic nello spazio vuoto, o `Esc`, non seleziona niente.
- `Ctrl+A` seleziona tutto nella cartella.

La barra sotto la griglia dice quante sono selezionate. **`Invio` apre tutte le foto selezionate**, ognuna nella
sua scheda (le cartelle tra loro vengono saltate).

## Trascinare le foto

Premi su una foto e trascinala: con lei vanno tutte le altre selezionate, e un'etichetta accanto al puntatore
dice quante sono e che cosa succede se le lasci lì.

- **Su una cartella**, una riga della scheda **Cartelle** o una cartella nella griglia: vengono **spostate** lì,
  o **copiate** tenendo premuto `Ctrl`. È come [Sposta in una cartella…](files.md): le loro modifiche le
  seguono, e niente viene sovrascritto.
- **Su una galleria**, o su **Segnate**: ci vengono messe; i file restano dove sono.
- Fermati su una cartella chiusa e si apre; fermati sulla scheda **Cartelle** o **Gallerie** e si mostra. Sul
  bordo alto o basso l'elenco scorre.
- `Esc` rinuncia, e così lasciarle in qualunque altro punto.
