# Preset

Salvare le regolazioni di una foto con un nome e darle a un'intera sessione.

> [!TIP]
> Per i valori di un solo modulo, salvati e applicati nella camera oscura, vedi [I tuoi preset](../darkroom/sidebar.md#your-presets).

Un preset conserva le regolazioni di una foto (tutte, o quelle di alcuni moduli) con le loro maschere, perché altre foto possano averle. Applicarlo a una foto è una sola modifica della sua cronologia: si annulla come ogni altra.

```console
bayerz preset save dusk photo.ORF
bayerz preset apply dusk ~/Pictures/trip/*.ORF
bayerz preset list
bayerz preset show dusk
```

Applicare un preset sostituisce le regolazioni con lo stesso nome e aggiunge le altre; il resto delle modifiche della foto resta com'era. `--modules exposure`, quando salvi, tiene solo le regolazioni di quei moduli.

I preset sono file, `NAME.bzp`, in `~/.config/bayerz/presets`. Mandane uno a un amico e lo applicherà indicando dov'è: `bayerz preset apply ~/Downloads/dusk.bzp photo.ORF`. Bayerz controlla un preset che viene da fuori con la stessa cura di un file delle modifiche.

> [!NOTE]
> La cronologia di ogni foto conserva ciò che il preset conteneva quando è stato applicato: cambiare o eliminare il preset più tardi non cambia le foto che l'hanno ricevuto.
