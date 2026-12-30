# get

Scrive i valori delle modifiche di una foto.

```console
bayerz get FILE [KEY...] [--variant NAME]
```

`get` scrive tutti i parametri delle modifiche, compresi quelli predefiniti, una riga `key = value`
ciascuno, nell'ordine della pipeline. Puoi ridare queste righe a `bayerz edit FILE set`.

Vedi anche i moduli che lavorano senza essere citati nelle modifiche: le alte luci, il bilanciamento
del bianco e l'esposizione della foto (con i valori della fotocamera, letti dal RAW, finché non li
cambi), la nitidezza di acquisizione e AgX. Quando il bilanciamento del bianco segue un preset,
temperatura e tinta non sono elencate, perché la luce la stabilisce il preset. Le maschere sono
scritte come `mask INSTANCE = …` e `named-mask NAME = …`, con le parole che accetta `edit`.

```console
bayerz get photo.ORF
named-mask sky = add luminance 60 70 100 100 intersect hue 200 220 270 290
highlights.method = reconstruct
white_balance.preset = as_shot
white_balance.adaptation = 100
capture_sharpening.amount = 100
capture_sharpening.radius = 0.7
capture_sharpening.threshold = 1
exposure.ev = 0.5
mask exposure:sky = add mask sky feather 20
exposure:sky.ev = -0.7
agx.white = 6.5
…
```

Aggiungi una KEY per vedere solo un parametro (`exposure:sky.ev`), un'istanza (`exposure:sky`) o una
maschera con nome (`named-mask:sky`). Con `--json`, ogni valore ha il suo tipo.
