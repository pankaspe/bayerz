# Quanto è veloce

Quanto impiega Bayerz a leggere un file RAW e a svilupparlo, misurato accanto ad altri programmi, compresi i casi in cui è più lento.

Tutti i numeri vengono da un solo computer: un processore Ryzen 7 5700G (8 core), una scheda grafica
Radeon RX 6650 XT, 16 GB di memoria. Sul tuo saranno diversi; le proporzioni dovrebbero essere simili.

## Dal RAW al JPEG

Una foto da 20 MP di una OM-1, dal file al JPEG finito, avvio del programma compreso:

| Programma | Tempo |
|---|---|
| Bayerz 0.4.6, sulla scheda grafica | 0,44 s |
| Bayerz 0.4.6, solo sul processore | 0,82 s |
| darktable-cli 5.6, con i suoi valori di base | 3,6 s |

Il lavoro non è lo stesso: darktable ha più moduli e un suo stile, e scrive tutta l'area del sensore.
Leggilo come un ordine di grandezza, non come una gara.

## Leggere i dati RAW

Il primo passo dello sviluppo è spacchettare i numeri scritti dalla fotocamera. Bayerz lo fa con
decodificatori suoi; altri programmi condividono poche librerie.

![Barre del tempo che quattro decodificatori impiegano su sette file. Bayerz è il più veloce su cinque; rawspeed lo è di poco sulla GH5 II, rawler sul DJI. La tabella qui sotto ha tutti i numeri.](../../images/decoding-it.svg)

Gli stessi numeri, in millisecondi (meno è meglio):

| File | Bayerz 0.12.2 | rawspeed (darktable) | rawler (RapidRAW) | LibRaw |
|---|---|---|---|---|
| OM-1, 20 MP | **165** | 221 | 308 | 416 |
| OM-1 High Res, 80 MP | **647** | 897 | 1132 | 1569 |
| Panasonic GH7, 25 MP | **90** | 146 | 209 | 151 |
| Panasonic GH5 II, 20 MP | 16,1 | **14,0** | 39,1 | 90,2 |
| Leica M240, 24 MP | **120** | 133 | 213 | 508 |
| DJI FC3170, 48 MP | 10,5 | 57,8 | **9,7** | 173 |
| Samsung GX20, 15 MP | **3,8** | 11,3 | 4,1 | 136 |

## Come si misura

- Ogni tempo è la mediana di più prove, mai la migliore.
- Ogni decodificatore usa tutti i suoi thread: rawspeed git 74821c0, rawler 0.8.0, LibRaw 0.22.3.
- I numeri sono di dicembre 2026 e dicono con quale versione di Bayerz sono stati presi.
- Il registro completo, con anche i casi più lenti, è in
  [docs/benchmarks.md](https://github.com/pankaspe/bayerz/blob/main/docs/benchmarks.md) (in inglese).
