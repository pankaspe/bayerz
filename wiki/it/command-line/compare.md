# compare

Mostra come le modifiche cambiano una foto: l'originale contro le modifiche, o due varianti.

```console
bayerz compare FILE [VARIANT [VARIANT]] [--set KEY=VALUE]... [--threshold DE] [--ignore X,Y,W,H]... [-o DIFF.png]
```

Sviluppa la foto due volte e confronta le due immagini pixel per pixel. Senza varianti: l'originale (nessuna modifica) contro la variante attuale. Una: l'originale contro quella. Due: la prima contro la seconda.

```console
bayerz compare photo.ORF
photo.ORF: original → default, 3888 × 5184
differ: 51.0 % of pixels by more than ΔE 2, within x 0-3887, y 0-5162
ΔE 2000:    mean 2.23, median 2.46, 95 % under 5.80, largest 6.45
lightness:  2.8 L* brighter on average
```

La differenza di colore è il ΔE 2000 della CIE: circa 1 si nota appena, 2 si vede mettendole una accanto all'altra.

| Opzione | Che cosa fa |
| --- | --- |
| `--set KEY=VALUE` | Cambia la seconda immagine solo per questa volta: per provare una modifica prima di farla. |
| `--threshold DE` | La differenza che conta, 2 se non la indichi. `match` è vero quando nessun pixel la supera. |
| `--ignore X,Y,W,H` | Lascia fuori un rettangolo (in pixel della foto dritta); si può ripetere. |
| `-o DIFF.png` | Un'immagine della differenza: grigio tenue dove le due concordano, dal giallo al rosso dove sono diverse. |
| `--backend auto\|gpu\|cpu` | Dove viene sviluppata la foto: la scheda grafica, il processore, o `auto` (se non dici altro). |
| `--device N` | L'N-esimo dispositivo grafico elencato da Vulkan, invece del migliore. |
