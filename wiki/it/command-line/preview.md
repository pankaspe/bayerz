# preview

Sviluppa in fretta una piccola immagine di un file RAW.

```console
bayerz preview FILE... -o OUT [OPTIONS]
```

È `render` con un lato lungo di 1568 pixel, se non dici altro (`--size N` per cambiarlo), e qualità JPEG 85. A metà della dimensione della foto o meno, ogni cella di 2 × 2 del sensore diventa un pixel invece di passare per tutta la demosaicizzazione: molto più veloce, e nitida quanto quella dimensione può mostrare.

Tutte le opzioni di `render` funzionano allo stesso modo.

```console
bayerz preview photo.ORF -o look.jpg
look.jpg: jpeg, 1176 × 1568, 8-bit, 106186 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23)), edit from photo.ORF.bz (default)
```
