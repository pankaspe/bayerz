# Il file delle modifiche

Il file di testo accanto a ogni foto che contiene le sue modifiche.

Le modifiche di `photo.ORF` stanno in `photo.ORF.bz`, nella stessa cartella (in inglese questo file si chiama *sidecar*). È testo semplice (ZON, il modo di scrivere i dati proprio di Zig), breve, che puoi copiare, salvare altrove, mettere sotto controllo di versione o eliminare senza rischi. Eliminarlo riporta la foto al suo aspetto iniziale.

Viene scritto tutto o per niente: quello nuovo è completo prima di sostituire il vecchio.

## Che cosa contiene

```zig
.{
    .schema = 16,
    .written_by = "Bayerz 0.12.10",
    .rating = 4,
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

- `schema`: la versione del formato. Bayerz legge tutte quelle più vecchie e scrive la più nuova; un file scritto da un Bayerz più nuovo viene letto ma mai sovrascritto.
- `written_by`: il Bayerz che l'ha salvato per ultimo.
- `rating`: la valutazione della foto, da 1 a 5 stelle o `.rejected`; assente quando non ne ha. È della foto, qualunque sia la variante (si dà nella [Libreria](../library/ratings.md#rating-photos) o con [`bayerz rate`](../command-line/rate.md)). Un file che contiene solo una valutazione non conta come modifica, e sparisce quando la si
  toglie.
- `current`: la [variante](../editing/variants.md) che usano i comandi.
- `edit`: le istanze nell'ordine in cui lavorano, e le maschere con nome.
- `history`: ogni modifica, con la sua ora; annullare e ripetere la percorrono.
- `snapshots`: i punti fissati, ognuno con la sua copia delle modifiche.

Il testo che contiene (il nome di un'istantanea, l'etichetta di un livello) è in UTF-8: qualunque alfabeto, ma niente `"` o `\` (non ci sono sequenze di escape), niente caratteri di controllo e niente caratteri invisibili che cambiano l'ordine di ciò che si vede. I nomi interni (varianti, istanze, maschere) restano `a-z`, cifre, `_` e `-`.

## Modificarlo a mano

Puoi farlo. Bayerz se ne accorge la prossima volta che legge il file, e registra il cambiamento nella cronologia come una sola voce, così si può annullare come ogni altro. Un file che non riesce a leggere non viene mai sovrascritto: la camera oscura apre la foto con le modifiche bloccate, e i comandi si fermano con un messaggio che indica la riga.
