# La tua prima foto

Da un file RAW a un JPEG finito, prima nella camera oscura e poi dalla riga di comando.

## Nella camera oscura

```console
bayerz darkroom photo.ORF
```

La foto si apre in una nuova scheda, già sviluppata sulla scheda grafica. La barra a destra elenca i
moduli dall'alto in basso, nell'ordine in cui lavorano sull'immagine. Per un primo giro:

1. **Bilanciamento del bianco.** Scegli una luce dall'elenco (Luce diurna, Nuvoloso, Ombra…), oppure
   premi **Preleva una zona neutra** e trascina su qualcosa che dovrebbe essere grigio.
2. **Esposizione.** Trascina il cursore, oppure puntalo e gira la rotella (con Maiusc per i passi
   fini).
3. **AgX.** Regola il contrasto e la saturazione dell'immagine finita.
4. **Prima e dopo.** Tieni premuto `\` per rivedere la foto senza modifiche, oppure premi `Y` per
   dividere la vista. Premilo ancora per dividerla in orizzontale e un'altra volta per avere due
   foto affiancate.
5. **Clipping.** `J` segna le alte luci bruciate, `Maiusc+J` le ombre chiuse.

Le modifiche vengono salvate in `photo.ORF.bz` mentre lavori, quindi puoi chiudere la finestra
quando vuoi. Con `Ctrl+Z` annulli l'ultima, e nella scheda Cronologia le trovi descritte tutte.

Quando la foto ti convince, premi `Ctrl+E` e scegli un preset, una dimensione e una cartella: le
opzioni sono spiegate in [Esportare una foto](../darkroom/export.md). Si può fare anche dalla riga
di comando:

```console
bayerz render photo.ORF -o photo.jpg
```

## Dalla riga di comando

```console
bayerz info photo.ORF
```

Mostra le informazioni contenute nel file: fotocamera, obiettivo, esposizione, bilanciamento del
bianco allo scatto, orientamento.

```console
bayerz preview photo.ORF -o look.jpg
```

Crea un'immagine di 1568 pixel sul lato lungo, in circa un terzo di secondo.

```console
bayerz edit photo.ORF set exposure.ev=0.5
exposure.ev = 0.5
photo.ORF.bz (default): saved; 1 to undo, 0 to redo
```

Ora la foto è più chiara di mezzo stop. Il RAW non è cambiato: il nuovo valore è nel file delle
modifiche, che viene letto dalla camera oscura e da tutti i comandi che sviluppano la foto. Sulla
riga di comando i decimali si scrivono con il punto, e i messaggi sono in inglese.

```console
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
bayerz edit photo.ORF set exposure:sky.ev=-0.7
```

Queste due righe aggiungono una seconda esposizione, chiamata `sky`, che agisce solo dove la foto è
chiara e blu. Come funziona è spiegato in [Maschere](../editing/masks.md).

> [!WARNING]
> La maschera da sola non cambia nulla, perché una nuova istanza parte dai valori predefiniti (qui 0
> EV), e Bayerz te lo segnala. È il secondo comando a darle un valore.

```console
bayerz render photo.ORF -o photo.jpg
```

> [!TIP]
> Se cambi idea, `bayerz edit photo.ORF undo` annulla l'ultima modifica. Con `bayerz get photo.ORF`
> vedi a che punto sei, e con `bayerz compare photo.ORF -o diff.png` cosa hanno cambiato le tue
> modifiche, e dove.
