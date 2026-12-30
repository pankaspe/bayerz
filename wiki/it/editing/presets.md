# Preset

Salva con un nome le regolazioni di una foto e usale su un'intera sessione.

> [!TIP]
> Per salvare e applicare i valori di un solo modulo nella camera oscura, vedi [I tuoi
> preset](../darkroom/sidebar.md#your-presets).

Un preset conserva le regolazioni di una foto, con le loro maschere, per poterle dare ad altre foto.
Può contenerle tutte, o solo quelle di alcuni moduli. Quando lo applichi, nella cronologia di ogni
foto compare una sola voce, che puoi annullare come le altre.

```console
bayerz preset save dusk photo.ORF
bayerz preset apply dusk ~/Pictures/trip/*.ORF
bayerz preset list
bayerz preset show dusk
```

Applicare un preset sostituisce le regolazioni con lo stesso nome e aggiunge le altre. Il resto
delle modifiche della foto non cambia. Per salvare solo le regolazioni di alcuni moduli usa per
esempio `--modules exposure`.

I preset sono file di nome `NAME.bzp`, in `~/.config/bayerz/presets`. Puoi mandarne uno a un amico,
che lo applicherà indicandone il percorso: `bayerz preset apply ~/Downloads/dusk.bzp photo.ORF`.
Bayerz controlla i preset che arrivano da fuori con la stessa cura dei file delle modifiche.

> [!NOTE]
> La cronologia di ogni foto conserva quello che il preset conteneva quando l'hai applicato. Se più
> tardi cambi o elimini il preset, quelle foto restano come sono.
