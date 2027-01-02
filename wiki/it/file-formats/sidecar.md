# Il file delle modifiche

Il file di testo accanto a ogni foto che ne conserva le modifiche.

Le modifiche di `photo.ORF` stanno in `photo.ORF.bz`, nella stessa cartella (in inglese questo file
si chiama *sidecar*). È un breve file di testo in ZON, la notazione che il linguaggio Zig usa per i
dati. Puoi copiarlo, salvarlo altrove, tenerlo sotto controllo di versione o eliminarlo senza
rischi. Se lo elimini, la foto torna al suo aspetto iniziale.

Bayerz completa il nuovo file prima di sostituire quello vecchio, quindi non ti ritrovi mai con un
file a metà.

## Cosa contiene

```zig
.{
    .schema = 17,
    .written_by = "Bayerz 0.16.10",
    .rating = 4,
    .tags = .{ "ghiacciaio", "Monte Rosa" },
    .current = "punchy",
    .variants = .{
        .{
            .name = "default",
            .edit = .{
                .instances = .{
                    .{ .module = .white_balance, .params = .{ .preset = .cloudy, .temperature = 5500, .tint = 0, .adaptation = 100 } },
                    .{ .module = .exposure, .params = .{ .ev = 0.5 } },
                },
                .masks = .{},
            },
            .history = .{
                .{ .at = "2026-12-04T09:44:36Z", .set = "exposure.ev=0.5" },
                .{ .at = "2026-12-04T09:44:36Z", .set = "white_balance.preset=cloudy" },
            },
            .snapshots = .{
                .{ .at = "2026-12-04T09:44:36Z", .name = "first look", .step = 2, .edit = .{ ... } },
            },
        },
        .{ .name = "punchy", ... },
    },
}
```

- `schema` è la versione del formato. Bayerz legge tutte quelle più vecchie e scrive la più nuova.
  Può leggere un file scritto da un Bayerz più nuovo, ma non lo sovrascrive mai.
- `written_by` è la versione di Bayerz che l'ha salvato per ultima.
- `rating` è la valutazione della foto, da 1 a 5 stelle o `.rejected`, e manca se non ce n'è una.
  Appartiene alla foto, non a una variante. La dai nella
  [Libreria](../library/ratings.md#rating-photos) o con [`bayerz rate`](../command-line/rate.md). Un
  file con la sola valutazione non conta come modifica, e viene eliminato quando la togli.
- `tags` sono i tag della foto, in ordine alfabetico, e mancano se non ce ne sono. Come la
  valutazione appartengono alla foto, e da soli non contano come modifica. Li dai nella
  [Libreria](../library/ratings.md#tags) o con [`bayerz tag`](../command-line/tag.md).
- `current` è la [variante](../editing/variants.md) usata dai comandi.
- `edit` contiene le istanze, nell'ordine in cui lavorano, e le maschere con nome.
- `history` contiene ogni modifica con la sua ora. Annulla e ripeti si muovono lungo questo elenco.
- `snapshots` contiene i punti fissati, ognuno con la sua copia delle modifiche.

Il testo al suo interno, come il nome di un'istantanea o l'etichetta di un livello, è in UTF-8 e può
essere in qualsiasi alfabeto. Non può contenere `"` o `\` (non ci sono sequenze di escape),
caratteri di controllo, o caratteri invisibili che cambiano l'ordine di quello che vedi. I nomi
interni (varianti, istanze, maschere) usano solo `a-z`, cifre, `_` e `-`.

## Modificarlo a mano

Puoi cambiare il file con un editor di testo. La prossima volta che Bayerz lo legge se ne accorge e
aggiunge le tue modifiche alla cronologia come una sola voce, che puoi annullare come le altre. Se
Bayerz non riesce a leggere il file, non lo sovrascrive mai. La camera oscura apre la foto con le
modifiche bloccate, e i comandi si fermano con un messaggio che indica la riga.
