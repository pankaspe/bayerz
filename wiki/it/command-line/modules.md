# modules

Elenca i moduli di sviluppo e i loro parametri.

```console
bayerz modules [--schema]
```

I moduli nell'ordine in cui lavorano nella pipeline: nome, sezione, se si può ripetere, se prende una maschera, e come è presente: *always on* (sempre attivo, la base di ogni foto), *first always* (la prima istanza è quella propria della foto, senza interruttore e senza maschera; le altre si possono spegnere), *on, switch* (attivo finché non lo spegni).

```console
highlights          base           once       no masks on, switch   Gives clipped highlights a likely colour instead of a pink cast
demosaic            base           once       no masks always on    Turns the sensor's colour mosaic into full colour pixels
white_balance       base           repeatable masks    first always Makes neutral what was neutral under the light of the scene: …
capture_sharpening  base           once       masks    on, switch   Undoes the softness the lens and the sensor give every picture, …
exposure            base           repeatable masks    first always Brightens or darkens the light before tone mapping, in stops
agx                 tone           once       no masks always on    Forms the picture from the scene's light and fits it to the display: …
```

| Opzione | Che cosa fa |
| --- | --- |
| `--schema` | Aggiunge ogni parametro: tipo, intervallo o scelte, unità, valore predefinito, e la chiave che accetta `edit set`. Con `--json` lo schema è sempre completo. |
