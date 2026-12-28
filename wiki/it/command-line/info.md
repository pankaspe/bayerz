# info

Mostra che cosa dice di sé un file RAW.

```console
bayerz info FILE [--structure]
```

Fotocamera, proprietario (artista, copyright), obiettivo, esposizione, bilanciamento del bianco come scattato, dove è stata scattata la foto (quando la fotocamera l'ha registrato) e i valori delle note del costruttore.

```console
Camera         OM Digital Solutions OM-1
Lens           OLYMPUS M.12-100mm F4.0
Exposure       1/2000 s, f/5.6, ISO 200, +0.7 EV, 25 mm
White balance  manual; as shot: red ×2.195, blue ×1.844
Orientation    rotated 270° CW
Image area     5184 × 3888 at (12, 12)
Previews       JPEG 3200 × 2400, 1025512 bytes at 0xcc00
```

Una foto che la fotocamera ha fatto da più esposizioni, o uno scatto di un bracketing o di una raffica, aggiunge le righe **Mode** e **Series**:

```console
Mode           Tripod High Res
Series         Exposure bracket, frame 6 of 7
```

Modi letti dai file OM System / Olympus: High Res su treppiede e a mano libera, Live ND e Live GND (con la loro forza, per esempio `Live ND64 (6 EV)`), Live Composite e Live Time, l'HDR e il focus stacking della fotocamera. Serie: bracketing (esposizione, bilanciamento del bianco, flash, fuoco, ISO), raffiche sequenziali e SH1/SH2, Pro Capture. Dai file Panasonic: il modo ad alta risoluzione, HDR, esposizione
multipla, raffiche e bracketing (esposizione, fuoco, bilanciamento del bianco, diaframma). Dai file Pentax: Pixel Shift; dai corpi EXR di Fujifilm, X10, X-S1 e XF1: due scatti. Di questi due si sviluppa il primo scatto, e la riga lo dice. Con `--json` sono l'oggetto `mode`, per esempio `"mode":{"series":{"kind":"bracket","varies":["exposure"],"shot":6,"of":7}}`.

Una foto con una posizione aggiunge una riga come `Location       41.18962° N, 73.90039° W, 120.1 m`; con `--json` è l'oggetto `location` (in gradi decimali, e in gradi, minuti e secondi come sono salvati).

| Opzione | Che cosa fa |
| --- | --- |
| `--structure` | Elenca ogni directory (IFD) e ogni voce del file con la sua posizione, e le anomalie trovate (cicli, collegamenti rotti). Uno strumento per ispezionare un file, non per giudicare se è sicuro. |
