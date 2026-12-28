# analyze

Misura i pixel bruciati e i toni di una foto sviluppata.

```console
bayerz analyze FILE [--variant NAME] [--set KEY=VALUE]... [--no-sidecar] [--backend auto|gpu|cpu] [--device N]
```

- Il sensore: quanti fotositi sono al livello del bianco, per ogni colore. Quella luce è persa qualunque siano le modifiche.
- La foto, sviluppata con le sue modifiche: i pixel con un canale vicino al bianco (alte luci, oltre il 98 % della scala) o vicino al nero (ombre, sotto il 2 %), e quelli con tutti e tre.
- Lo scatto: il raggio della sfocatura che la nitidezza di acquisizione legge dalla foto, e da quanti punti di luce nitidi; «not read» quando sono troppo pochi (allora si usa Raggio).
- La luminosità (L* CIE, 0 nero, 100 bianco): media, mediana, i livelli sotto e sopra i quali sta l'1 % dei pixel, e la parte di pixel in ogni decimo.

```console
sensor:     0.16 % of photosites clipped (red 0.00 %, green 0.32 %, blue 0.01 %)
capture:    blur radius 0.88 px, read from 205 points
highlights: 0.00 % of pixels with a channel near white, 0.00 % all three
shadows:    50.1 % of pixels with a channel near black, 44.6 % all three
lightness:  L* mean 14.6, median 3.7; 1 % under 0.0, 1 % over 75.5
```

| Opzione | Che cosa fa |
| --- | --- |
| `--set KEY=VALUE` | Misura con una modifica, senza salvarla. |
| `--backend auto\|gpu\|cpu` | Dove viene sviluppata la foto: la scheda grafica, il processore, o `auto` (se non dici altro). |
| `--device N` | L'N-esimo dispositivo grafico elencato da Vulkan, invece del migliore. |

`--json` aggiunge gli istogrammi di R, G, B e L*, 256 intervalli ciascuno.
