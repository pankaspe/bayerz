# get

Mostra i valori delle modifiche di una foto.

```console
bayerz get FILE [KEY...] [--variant NAME]
```

Scrive ogni parametro delle modifiche, compresi quelli predefiniti, una riga `key = value` ciascuno nell'ordine della pipeline: ciò che `bayerz edit FILE set` accetta di nuovo. Mostra anche ciò che lavora senza che le modifiche lo nominino: le alte luci, il bilanciamento del bianco e l'esposizione propri della foto (quelli della fotocamera, letti dal RAW finché non li tocchi), la nitidezza di acquisizione e
AgX. Un bilanciamento del bianco che segue un preset non mostra temperatura e tinta (la luce del preset è sua). Le maschere sono righe `mask INSTANCE = …` e `named-mask NAME = …`, nelle parole che usa `edit`.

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

Una KEY restringe l'elenco: un parametro (`exposure:sky.ev`), un'istanza (`exposure:sky`) o una maschera con nome (`named-mask:sky`). Con `--json`, i valori hanno il loro tipo.
