# preview

Sviluppa in fretta una piccola immagine da un file RAW.

```console
bayerz preview FILE... -o OUT [OPTIONS]
```

`preview` funziona come `render`, ma il lato lungo è di 1568 pixel (lo cambi con `--size N`) e la
qualità JPEG è 85. Quando l'immagine è grande la metà della foto o meno, ogni cella di 2 × 2 del
sensore diventa un pixel, senza la demosaicizzazione completa. È molto più veloce, e a quella
dimensione altrettanto nitida.

Anche qui funzionano tutte le opzioni di `render`.

```console
bayerz preview photo.ORF -o look.jpg
look.jpg: jpeg, 1176 × 1568, 8-bit, 106186 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23)), edit from photo.ORF.bz (default)
```
