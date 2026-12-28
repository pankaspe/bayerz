# La tua prima foto

Da un file RAW a un JPEG finito, nella camera oscura o dalla riga di comando.

## Nella camera oscura

```console
bayerz darkroom photo.ORF
```

La foto si apre in una scheda sua, sviluppata sulla scheda grafica. A destra c'è la barra dei
moduli, dall'alto in basso nell'ordine in cui la foto li attraversa.

1. **Bilanciamento del bianco.** Scegli una luce dall'elenco (Luce diurna, Nuvoloso, Ombra…),
   oppure premi **Preleva una zona neutra** e trascina su qualcosa che dovrebbe essere grigio.
2. **Esposizione.** Trascina il cursore, o vacci sopra e gira la rotella (con Maiusc a passi fini).
3. **AgX.** Contrasto e saturazione sull'immagine finita.
4. **Prima e dopo.** Tieni premuto `\` per vedere la foto senza modifiche, o premi `Y` per dividere
   la vista in due (ancora: divisa in orizzontale, poi due foto affiancate).
5. **Clipping.** `J` segna le alte luci bruciate, `Maiusc+J` le ombre chiuse.

Ogni modifica viene salvata in `photo.ORF.bz` mentre la fai: chiudi la finestra quando vuoi.
`Ctrl+Z` annulla, e la scheda Cronologia elenca ogni modifica a parole.

Per esportare premi `Ctrl+E` e scegli un preset, una dimensione e una cartella: vedi
[Esportare una foto](../darkroom/export.md). La riga di comando fa lo stesso:

```console
bayerz render photo.ORF -o photo.jpg
```

## Dalla riga di comando

```console
bayerz info photo.ORF
```

Fotocamera, obiettivo, esposizione, bilanciamento del bianco dello scatto, orientamento: quello che
il file dice di sé.

```console
bayerz preview photo.ORF -o look.jpg
```

Un'immagine di 1568 pixel sul lato lungo, in circa un terzo di secondo.

```console
bayerz edit photo.ORF set exposure.ev=0.5
exposure.ev = 0.5
photo.ORF.bz (default): saved; 1 to undo, 0 to redo
```

Mezzo stop più chiara. La modifica non è nel file RAW: è nel file delle modifiche, che ogni comando
che sviluppa la foto legge, camera oscura compresa. Sulla riga di comando i numeri si scrivono con
il punto, e i messaggi sono in inglese.

```console
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
bayerz edit photo.ORF set exposure:sky.ev=-0.7
```

Una seconda esposizione, chiamata `sky`, che agisce solo dove la foto è chiara e blu.
I dettagli sono in [Maschere](../editing/masks.md).

> [!WARNING]
> La maschera da sola non cambia niente: una nuova istanza parte dai suoi valori di base (qui 0 EV),
> e Bayerz lo dice. È il secondo comando a darle il suo valore.

```console
bayerz render photo.ORF -o photo.jpg
```

> [!TIP]
> Hai cambiato idea? `bayerz edit photo.ORF undo` toglie l'ultima modifica, `bayerz get
> photo.ORF` mostra a che punto sei, e `bayerz compare photo.ORF -o diff.png` mostra che cosa hanno
> cambiato le modifiche, e dove.
