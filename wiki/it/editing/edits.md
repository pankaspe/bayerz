# Modifiche e file delle modifiche

Come vengono conservate le modifiche: il loro file, le istanze, le chiavi, come spegnere e come provare senza salvare.

Bayerz non cambia mai il tuo file RAW. Le modifiche di `photo.ORF` stanno in `photo.ORF.bz`, il suo file delle modifiche (in inglese *sidecar*): un
breve file di testo che puoi copiare, salvare altrove o eliminare. Eliminalo e la foto torna al suo aspetto iniziale. La camera oscura e la riga di
comando leggono e scrivono lo stesso file.

## Istanze

Una foto viene sviluppata da [moduli](../modules/overview.md), sempre nello stesso ordine. Alcuni lavorano una volta sola, come la demosaicizzazione e
AgX. Altri si possono ripetere: bilanciamento del bianco ed esposizione. Ogni copia è un'istanza, con un nome a tua scelta dopo i due punti: `exposure` è
quella senza nome, propria della foto (sempre presente, la prima, senza maschera), e `exposure:sky` ed `exposure:face` sono altre due, ognuna con la sua
[maschera](masks.md). Le istanze aggiunte di un modulo lavorano nell'ordine in cui le hai aggiunte.

## Chiavi

Un parametro si indica con il suo modulo, un'istanza facoltativa e il campo: `exposure.ev`, `exposure:sky.ev`. `bayerz modules --schema` elenca ogni campo
con il suo intervallo e il valore predefinito.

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

Ciò che `get` scrive si può incollare di nuovo in `edit … set`: `KEY = VALUE` in tre parole funziona come `KEY=VALUE`.

## Spegnere e azzerare

`bayerz edit photo.ORF off exposure:sky` spegne un'istanza: mantiene le sue impostazioni e non fa niente fino a `on exposure:sky` (nella camera oscura,
l'interruttore nella riga del modulo). La demosaicizzazione e AgX formano ogni immagine e sono sempre attive, e così il bilanciamento del bianco e
l'esposizione della foto (`white_balance`, `exposure`); nella camera oscura il loro interruttore è bloccato su acceso. Pixel caldi, alte luci e nitidezza di
acquisizione sono attivi finché non li spegni.

`bayerz edit photo.ORF reset exposure:sky` riporta i valori di un'istanza ai predefiniti, lasciandola accesa o spenta com'era e con la sua maschera (nella
camera oscura, ↺ nella riga); `reset exposure` e `reset white_balance` tornano a quelli della fotocamera. `remove exposure:sky` toglie del tutto un'istanza.

## Ogni modifica viene conservata

Ogni modifica è una voce della [cronologia](history.md), con la sua ora, e viene salvata subito. Tutte le modifiche di un comando vengono salvate insieme, o
nessuna; un trascinamento nella camera oscura è una sola modifica, salvata quando lasci.

Puoi modificare a mano il file delle modifiche: Bayerz se ne accorge, registra nella cronologia ciò che hai cambiato, e lo si può annullare come qualunque altra
modifica. Il suo formato è descritto in [Il file delle modifiche](../file-formats/sidecar.md).

## Provare senza salvare

`render`, `preview`, `analyze` e `compare` accettano `--set KEY=VALUE` (e `--ev`) per provare una modifica una volta sola, senza scrivere il file delle modifiche.
`--no-sidecar` lo ignora del tutto.
