# Stelle, tag, segni e serie

Come mettere ordine tra le foto di una giornata: le stelle, gli scarti, i tag che dicono cosa c'è
nella foto, i segni per quelle da riprendere e le serie, che tengono insieme bracketing e raffiche.

## Valutare le foto

La valutazione è il modo più rapido per fare una prima selezione. Con i tasti **da `1` a `5`** dai
alle foto selezionate quel numero di stelle, con **`0`** togli la valutazione e con **`X`** le
scarti. Premi di nuovo `X` per ripensarci (se le foto sono più d'una, vale solo quando erano già
tutte scartate; altrimenti le scarta tutte). Una foto ha delle stelle oppure è scartata, mai tutte e
due le cose. Funzionano anche i numeri del tastierino.

Puoi usare anche il puntatore. Quando passi sopra una miniatura, in basso a sinistra compaiono
cinque stelle, che si accendono fino a quella che stai indicando: con un clic le assegni alla foto,
con un clic su quelle che ha già le togli. La selezione non cambia. Le stelle della foto scelta si
trovano anche in fondo alla barra laterale, insieme ai dati di scatto, e in cima alle sue
[informazioni](info.md), e funzionano allo stesso modo.

Sulla miniatura le stelle sono in basso a sinistra, su un'etichetta scura. Le foto scartate sono
attenuate e hanno un cerchio barrato in basso a destra. Il suggerimento lo dice anche a parole («3
stelle», «Scartata»). Quando guardi una foto in grande valgono gli stessi tasti, e puoi cliccare le
cinque stelle nella barra sotto la foto, dove quelle assegnate sono piene e nel colore d'accento.

La valutazione appartiene alla foto, non a una sua variante. È salvata nel [file delle
modifiche](../file-formats/sidecar.md), quindi resta con la foto quando la rinomini, la copi o la
sposti, e la [riga di comando](../command-line/rate.md) può leggerla. Se valuti una foto che non hai
mai modificato, Bayerz crea un file con la sola valutazione, senza considerarla modificata; se poi
togli la valutazione, il file viene eliminato. La scrittura avviene in secondo piano, così puoi
valutare centinaia di foto in un colpo solo senza aspettare il disco. Se Bayerz non riesce a leggere
un file delle modifiche, o se è stato salvato da una versione più nuova, lo lascia com'è e ti spiega
il motivo nella barra.

## Tag

Un tag è una parola o due scelte da te, come `ghiacciaio` o `Monte Rosa`, che ti permette di
ritrovare una foto per quello che contiene.

I tag della foto scelta sono in fondo alla barra laterale, sotto i dati di scatto. Con un clic sulla
**×** ne togli uno; per aggiungerne scrivi nella riga sotto e premi `Invio`. Se li separi con una
virgola, puoi aggiungerne più d'uno insieme.

Per dare un tag a più foto, selezionale e premi **`T`**, oppure scegli **Tag…** nel menu. Si apre un
riquadro con tutti i tag della tua Libreria, e in cima ci sono quelli delle foto selezionate. Il
segno di spunta vuol dire che il tag è su tutte le foto, il trattino che è solo su alcune, e accanto
leggi quante («2 di 4»). Con un clic dai il tag a tutte, o lo togli se ce l'hanno già tutte. Mentre
scrivi, l'elenco si riduce ai tag che corrispondono, e `Invio` aggiunge quello che hai scritto, che
sia nuovo o no. Puoi anche scorrere l'elenco con `↑` `↓` e premere `Invio`. `Esc` chiude il
riquadro. `T` funziona anche mentre guardi una foto in grande.

Un tag può avere fino a 32 caratteri. Gli spazi vanno bene; virgole, virgolette doppie e barre
rovesciate no. Le maiuscole non contano: se usi già `Alba` e scrivi `alba`, la foto prende `Alba`.
Tutti i tag di una foto possono occupare fino a 1024 byte, cioè diverse decine.

Per ritrovare le foto usa la riga **Tag** della [barra dei filtri](filters.md), o scrivi il tag nel
campo di ricerca. Come la valutazione, i tag appartengono alla foto e sono salvati nel suo [file
delle modifiche](../file-formats/sidecar.md): la seguono quando la rinomini, la copi o la sposti, e
[`bayerz tag`](../command-line/tag.md) può leggerli e cambiarli. Una foto che ha solo dei tag non
conta come modificata. Per ora Bayerz non scrive i tag nelle immagini esportate, e non legge quelli
di altri programmi.

## Foto segnate

Il segno è un segnalibro, per le foto su cui vuoi tornare. Premi **`M`** per segnare le foto
selezionate, o per togliere il segno quando ce l'hanno tutte. Puoi anche fare clic sul nastro
accanto alle stelle, in fondo alla barra laterale, o scegliere **Segna** nel menu. Le foto segnate
hanno un nastro bianco in alto a destra, e **Segnate**, in cima alla barra laterale, le riunisce
tutte, ovunque si trovino; da lì, con `Canc`, togli il segno. Per dire quanto è bella una foto ci
sono le stelle: il segno è solo un promemoria.

## Serie

Gli scatti di un bracketing o di una raffica (anche Pro Capture) vengono mostrati come **una sola
pila**: la foto di copertina con due carte dietro e, in alto a destra, il simbolo della serie con il
numero degli scatti. Fai **clic su quel numero**, o premi **`S`**, per aprire la serie lì dov'è. Gli
scatti si dispongono uno dopo l'altro sotto una linea arancione, ognuno con il suo numero (`2/5`).
Per richiuderla fai clic su `‹ 1/5`, sul primo scatto, o premi ancora `S`. Anche nel menu della foto
trovi **Apri la serie** e **Chiudi la serie**.

- Bayerz riconosce una serie da quello che la fotocamera ha scritto nei file: la modalità di scatto,
  il numero dello scatto, la stessa fotocamera e scatti molto ravvicinati (entro 2 secondi per una
  raffica e 10 per un bracketing, tenendo conto delle esposizioni più lunghe).
- La copertina è lo scatto con più stelle, oppure il primo se nessuno ne ha.
- **Aprire** una pila chiusa (doppio clic, `Invio`) apre tutti i suoi scatti in schede, e anche
  copiarla, spostarla o eliminarla vale per tutti. Le **stelle**, invece, vanno solo alla copertina:
  per valutare gli altri scatti, apri la serie.
- I numeri nella barra, nelle intestazioni delle uscite e nella vista per data contano tutti gli
  scatti.
- Con un [filtro](filters.md) attivo, la serie contiene solo gli scatti che lo passano. Se ne resta
  uno solo, lo vedi come una foto singola.
- Quando chiudi Bayerz, non viene ricordato quali serie erano aperte.
