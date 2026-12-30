# info

Mostra le informazioni contenute in un file RAW.

```console
bayerz info FILE [--structure]
```

Vedi la fotocamera, il proprietario (artista e copyright), l'obiettivo, l'esposizione, il
bilanciamento del bianco dello scatto, dove è stata scattata la foto se la fotocamera l'ha
registrato, e i valori delle note del costruttore.

```console
Camera         OM Digital Solutions OM-1
Lens           OLYMPUS M.12-100mm F4.0
Exposure       1/2000 s, f/5.6, ISO 200, +0.7 EV, 25 mm
White balance  manual; as shot: red ×2.195, blue ×1.844
Orientation    rotated 270° CW
Image area     5184 × 3888 at (12, 12)
Previews       JPEG 3200 × 2400, 1025512 bytes at 0xcc00
```

Se la fotocamera ha creato la foto da più esposizioni, o se è uno scatto di un bracketing o di una
raffica, vedi anche le righe **Mode** e **Series**:

```console
Mode           Tripod High Res
Series         Exposure bracket, frame 6 of 7
```

Questi sono i modi e le serie che Bayerz riconosce:

- **OM System e Olympus**: High Res su treppiede e a mano libera, Live ND e Live GND (con la loro
  forza, per esempio `Live ND64 (6 EV)`), Live Composite e Live Time, l'HDR e il focus stacking
  della fotocamera; bracketing (esposizione, bilanciamento del bianco, flash, fuoco, ISO), raffiche
  sequenziali e SH1/SH2, Pro Capture.
- **Panasonic**: il modo ad alta risoluzione, HDR, esposizione multipla, raffiche e bracketing
  (esposizione, fuoco, bilanciamento del bianco, diaframma).
- **Pentax**: Pixel Shift.
- **Fujifilm**: i due scatti dei corpi EXR X10, X-S1 e XF1.

Per Pixel Shift e i corpi EXR viene sviluppato solo il primo scatto, e la riga lo segnala. Con
`--json` trovi tutto questo nell'oggetto `mode`, per esempio
`"mode":{"series":{"kind":"bracket","varies":["exposure"],"shot":6,"of":7}}`.

Se la foto ha una posizione, c'è anche una riga come `Location       41.18962° N, 73.90039° W, 120.1
m`. Con `--json` è l'oggetto `location`, in gradi decimali e in gradi, minuti e secondi come sono
salvati nel file.

| Opzione | Cosa fa |
| --- | --- |
| `--structure` | Elenca ogni directory (IFD) e ogni voce del file con la sua posizione, e le anomalie trovate (cicli, collegamenti rotti). Serve a ispezionare un file, non a stabilire se è sicuro. |
