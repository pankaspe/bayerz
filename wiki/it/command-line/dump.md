# dump

Salva in un file separato i dati del sensore di un RAW, o l'anteprima che ci ha messo la fotocamera.

```console
bayerz dump FILE -o OUT [--preview]
```

I dati del sensore vengono scritti come sono stati registrati, su tutta la sua superficie e senza
nessuna elaborazione, in un PGM a 16 bit (o in un PPM per un DNG lineare). Il fondo scala è il più
piccolo 2^k − 1 che contiene tutti i valori.

| Opzione | Cosa fa |
| --- | --- |
| `--preview` | Scrive invece il JPEG più grande contenuto nel RAW, byte per byte. |

```console
bayerz dump photo.ORF -o sensor.pgm
bayerz dump photo.ORF -o camera.jpg --preview
```
