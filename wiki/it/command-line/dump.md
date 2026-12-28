# dump

Scrive in un file i dati del sensore di un RAW, o l'anteprima che la fotocamera ci ha messo dentro.

```console
bayerz dump FILE -o OUT [--preview]
```

Scrive i valori del sensore come sono registrati, tutta la sua superficie senza nessuna elaborazione, come un PGM a 16 bit (PPM per un DNG lineare). Il fondo scala è il più piccolo 2^k − 1 che contiene tutti i valori.

| Opzione | Che cosa fa |
| --- | --- |
| `--preview` | Scrive invece il JPEG più grande che la fotocamera ci ha messo dentro, byte per byte. |

```console
bayerz dump photo.ORF -o sensor.pgm
bayerz dump photo.ORF -o camera.jpg --preview
```
