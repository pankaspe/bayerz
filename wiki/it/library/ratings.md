# Stelle, segni e serie

Fare ordine in una giornata di foto: le stelle, le foto scartate, i segni per tornarci, e gli scatti di un bracketing o di una raffica tenuti insieme.

## Valutare le foto

Con una valutazione si fa prima a mettere ordine nelle foto di una giornata: **da `1` a `5`** danno quelle
stelle alle foto selezionate, **`0`** toglie la valutazione e **`X`** le scarta (un altro `X` toglie lo scarto;
su più foto le scarta tutte, a meno che lo fossero già tutte). Una foto ha delle stelle o è scartata, mai
entrambe le cose. Funzionano anche i numeri del tastierino.

Le stelle si danno anche con il puntatore: sopra una miniatura compaiono cinque stelle in basso a sinistra; si
accendono fino a quella sotto il puntatore, e un clic dà alla foto quelle stelle (un clic su quelle che ha già le
toglie), senza cambiare la selezione. Le stelle e i dati di scatto della foto scelta sono anche in fondo alla
barra laterale, sotto l'elenco, da cliccare allo stesso modo, e in cima alle sue [informazioni](info.md).

Le stelle si vedono in basso a sinistra sulla miniatura, su un'etichetta scura; una foto scartata è attenuata,
con un cerchio barrato in basso a destra. Il suggerimento lo dice a parole («3 stelle», «Scartata»). Quando
guardi una foto in grande, gli stessi tasti valutano la foto mostrata, e la barra sotto mostra le sue cinque
stelle, quelle date piene e nel colore d'accento, anche queste da cliccare.

La valutazione è della foto, non di una sua variante: sta nel suo [file delle modifiche](../file-formats/sidecar.md)
accanto alle modifiche, quindi va dove va la foto (rinominata, copiata, spostata) e la
[riga di comando](../command-line/rate.md) la legge. Una foto valutata ma mai modificata riceve un file delle
modifiche con la sola valutazione, e non viene segnata come modificata; togliendo la valutazione, il file viene
eliminato. La scrittura avviene in secondo piano, quindi valutare centinaia di foto insieme non fa mai aspettare
il disco; un file delle modifiche che Bayerz non riesce a leggere (o salvato da un Bayerz più nuovo) resta
com'è, e la barra dice perché.

## Foto segnate

Un segno è un segnalibro su una foto: *su questa voglio tornare*. **`M`** segna le foto selezionate (o toglie il
segno quando ce l'hanno tutte), e lo stesso fa il nastro accanto alle stelle della foto scelta, in fondo alla
barra laterale, o **Segna** nel menu. Una foto segnata ha un nastro bianco in alto a destra. **Segnate**, in cima
alla barra laterale, le mostra tutte, ovunque siano; lì `Canc` toglie il segno. Un segno non dice niente su quanto
è bella una foto (per quello ci sono le stelle): è un promemoria.

## Serie

Gli scatti di un bracketing o di una raffica (anche Pro Capture) sono mostrati come **una sola pila**: la
copertina della serie con due carte dietro e, in alto a destra, il simbolo della serie e quanti scatti contiene.
Un **clic su quel numero**, o **`S`**, la apre dov'è: i suoi scatti si susseguono, con una linea arancione sopra,
ognuno numerato (`2/5`); il primo porta `‹ 1/5`, e un clic lì (o un altro `S`) la chiude. Anche il menu di una
foto in una serie ha **Apri la serie** o **Chiudi la serie**.

- Bayerz riconosce una serie da ciò che la fotocamera ha scritto in ogni file: la modalità di scatto, il numero
  dello scatto, la stessa fotocamera, scatti ravvicinati (entro 2 secondi per una raffica, 10 per un
  bracketing, tenendo conto delle esposizioni più lunghe).
- La copertina è lo scatto con più stelle, altrimenti il primo.
- **Aprire** una pila chiusa (doppio clic, `Invio`) apre tutti i suoi scatti in schede; anche copiarla,
  spostarla ed eliminarla li prende tutti. Le **stelle** che le dai vanno solo alla copertina: apri la serie per
  valutare gli altri.
- I conti nella barra, nelle intestazioni delle uscite e per data contano ogni scatto.
- Con un [filtro](filters.md), una serie contiene solo gli scatti che passano; se ne resta uno, è mostrato da
  solo.
- Quali serie sono aperte non viene ricordato quando Bayerz si chiude.
