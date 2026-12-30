# Modifiche e file delle modifiche

Dove vengono conservate le modifiche, come dare un nome a un modulo e ripeterlo, come spegnere
qualcosa e come provare un cambiamento senza salvarlo.

Bayerz non cambia mai i tuoi file RAW. Le modifiche di `photo.ORF` stanno in `photo.ORF.bz`, il suo
file delle modifiche (in inglese *sidecar*): un breve file di testo accanto alla foto, che puoi
copiare, salvare altrove o eliminare. Se lo elimini, la foto torna al suo aspetto iniziale. La
camera oscura e la riga di comando usano lo stesso file.

## Istanze

Una foto viene sviluppata da una serie di [moduli](../modules/overview.md), sempre nello stesso
ordine. Alcuni, come la demosaicizzazione e AgX, lavorano una volta sola. Altri si possono ripetere,
come il bilanciamento del bianco e l'esposizione, e ogni copia si chiama istanza. Le dai un nome
dopo i due punti. `exposure` senza nome è quella della foto: c'è sempre, lavora per prima e non ha
maschera. `exposure:sky` ed `exposure:face` sono altre due, ognuna con la sua [maschera](masks.md).
Le istanze aggiunte lavorano nell'ordine in cui le hai aggiunte.

## Chiavi

Per indicare un parametro scrivi il modulo, l'istanza se c'è, e il campo: `exposure.ev`,
`exposure:sky.ev`. `bayerz modules --schema` elenca tutti i campi con i loro intervalli e valori
predefiniti.

```console
bayerz edit photo.ORF set exposure.ev=0.5 exposure:sky.ev=-0.7
bayerz get photo.ORF
highlights.method = reconstruct
white_balance.preset = as_shot
…
exposure.ev = 0.5
mask exposure:sky = add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
exposure:sky.ev = -0.7
…
```

Puoi incollare quello che scrive `get` direttamente in `edit … set`, perché `KEY = VALUE` in tre
parole funziona come `KEY=VALUE`.

## Spegnere e azzerare

`bayerz edit photo.ORF off exposure:sky` spegne un'istanza. Le sue impostazioni restano, ma non ha
effetto finché non scrivi `on exposure:sky`. Nella camera oscura usa l'interruttore nella riga del
modulo.

Alcuni moduli non si possono spegnere. La demosaicizzazione e AgX servono a formare qualsiasi
immagine, e il bilanciamento del bianco e l'esposizione della foto (`white_balance`, `exposure`)
sono sempre attivi; nella camera oscura il loro interruttore è bloccato. Pixel caldi, alte luci e
nitidezza di acquisizione sono attivi finché non li spegni.

`bayerz edit photo.ORF reset exposure:sky` riporta i valori di un'istanza a quelli predefiniti,
senza toccare la maschera e senza accenderla o spegnerla (nella camera oscura, ↺ nella riga). `reset
exposure` e `reset white_balance` tornano ai valori della fotocamera. Per eliminare del tutto
un'istanza usa `remove exposure:sky`.

## Ogni modifica viene conservata

Ogni modifica viene salvata subito e aggiunta alla [cronologia](history.md) con la sua ora. Quelle
di uno stesso comando vengono salvate tutte insieme, o nessuna. Nella camera oscura un trascinamento
conta come una sola modifica, salvata quando rilasci.

Puoi anche modificare il file a mano. Bayerz se ne accorge e registra nella cronologia quello che
hai cambiato, così puoi annullarlo come tutto il resto. Il formato è descritto in [Il file delle
modifiche](../file-formats/sidecar.md).

## Provare senza salvare

Con `render`, `preview`, `analyze` e `compare` puoi usare `--set KEY=VALUE` (e `--ev`) per provare
un cambiamento una volta sola, senza scrivere il file delle modifiche. Con `--no-sidecar` lo
ignorano del tutto.
