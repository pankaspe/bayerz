# edit

Cambia le modifiche di una foto, con i suoi parametri, le maschere e le istanze. Puoi anche
incollare le modifiche di un'altra foto, annullare e ripetere.

```console
bayerz edit FILE [--variant NAME] ACTION ...
```

Le modifiche stanno nel file accanto alla foto, `FILE.bz`, che Bayerz crea quando serve. Il comando
cambia la variante attuale, o quella che indichi con `--variant NAME`.

| Opzione | Cosa fa |
| --- | --- |
| `set KEY=VALUE...` | Imposta i parametri: `module.field` o `module:instance.field`. Un'istanza che manca viene aggiunta. Funziona anche `KEY = VALUE` in tre parole, come lo scrive `get`. Un'istanza con un nome accetta un'etichetta, che la camera oscura mostra al posto del nome: `module:instance.label=WORDS` (da 1 a 32 caratteri di qualunque alfabeto, anche accentati, ma non virgolette e barre rovesciate; vuota la toglie); la chiave conserva il nome. `module:*.enabled=false` (o `true`) spegne o accende tutte le istanze di un modulo che lo permettono, come una sola modifica. |
| `remove INSTANCE...` | Toglie `module:instance`, o quella senza nome di un modulo (un modulo che lavora una volta sola torna ai valori predefiniti). `remove named-mask:NAME` elimina una maschera con nome che nessuna istanza usa. |
| `reset INSTANCE...` | Riporta i valori di un'istanza a quelli predefiniti del modulo; resta dov'è, accesa o spenta, con la sua maschera. Il bilanciamento del bianco e l'esposizione propri della foto tornano a quelli della fotocamera. |
| `off INSTANCE... / on INSTANCE...` | Spegne le istanze (che conservano i loro valori ma non hanno effetto) o le riaccende. Sempre attivi: la demosaicizzazione, AgX, e il bilanciamento del bianco e l'esposizione propri della foto (`white_balance`, `exposure`). Pixel caldi, alte luci e nitidezza di acquisizione sono attivi finché non li spegni (`off hot_pixels`, `off highlights`, `off capture_sharpening`); la riduzione del rumore è spenta finché non la accendi (`on denoise`). |
| `mask INSTANCE [PART...] [SETTING...]` | Dà a un'istanza una maschera (intervalli, forme, maschere con nome), al posto di quella che aveva; aggiunge l'istanza quando serve, e lo dice. Vedi Maschere. |
| `named-mask NAME [PART...] [SETTING...]` | Definisce una maschera che qualunque istanza può usare (senza opacità). |
| `rename-mask NAME TO` | Rinomina una maschera con nome; le istanze che la usano la seguono. |
| `delete-mask NAME` | Toglie una maschera con nome; ogni istanza che la usa ne riceve prima una copia propria (`NAME_2`, `NAME_3`…), così la foto non cambia. |
| `detach INSTANCE NAME` | Dà a un'istanza una copia tutta sua della maschera con nome NAME (`NAME_2`…) al posto di NAME: la foto non cambia, e i cambiamenti successivi a NAME non la raggiungono più. |
| `retouch add SPOT` / `retouch remove N` | Copre un piccolo oggetto (polvere sul sensore, un rametto, una scia nel cielo) con l'immagine che ha vicino, o toglie il punto N (da 1, come li elenca `get`). SPOT è una forma seguita dalle sue impostazioni: `circle X Y R`, o `path X Y [in DX DY] [out DX DY] X Y ...` (un tracciato chiuso che passa per tre o più punti); poi `from DX DY` (da dove prendere l'immagine; se manca, Bayerz cerca nel file RAW il posto migliore lì vicino), `soft S` (fin dove svanisce, 0.002 del lato lungo se non lo indichi), `heal` (predefinito) o `clone`, `opacity O`. Le posizioni sono frazioni dell'immagine come la registra il sensore, prima che venga raddrizzata, corretta per l'obiettivo e ritagliata (`bayerz info` scrive l'orientamento): la polvere sta nello stesso posto in ogni foto di una sessione. Vedi [Ritocco](../modules/retouch.md). |
| `pick-white [INSTANCE] X Y [W H]` | Bilancia la foto in base a qualcosa che dovrebbe essere neutro: la zona della foto raddrizzata in X Y, larga W e alta H (frazioni; un punto se non le indichi), letta dal file RAW e presa come grigia. Imposta temperatura e tinta di INSTANCE (`white_balance` se non la indichi), che diventa personalizzata. |
| `auto-range` | Imposta il bianco e il nero di AgX per contenere la luce della foto: sviluppata a metà dimensione con le modifiche fatte fin lì e misurata, la sua luce più chiara (tranne qualche riflesso) cade vicino al bianco e la più scura (tranne qualche ombra) vicino al nero. Con `--json`, la gamma trovata. |
| `paste OTHER` | Le modifiche diventano quelle della foto OTHER (la sua variante attuale; nessuna quando non ha un file delle modifiche), tutte, come una sola modifica: è il `Ctrl+Maiusc+C` e `Ctrl+Maiusc+V` della camera oscura. |
| `undo [N]` | Toglie le ultime N modifiche (1 se non lo indichi). |
| `redo [N]` | Riporta ciò che è stato annullato. Una nuova modifica elimina ciò che resta da ripetere. |

```console
bayerz edit photo.ORF set exposure.ev=0.5
bayerz edit photo.ORF mask exposure:shadows add luminance 0 0 25 35 feather 20
bayerz edit photo.ORF set exposure:shadows.ev=0.8
bayerz edit photo.ORF undo 2
bayerz edit photo.ORF remove exposure:shadows
bayerz edit photo.ORF reset white_balance
bayerz edit photo.ORF paste other.ORF
bayerz edit photo.ORF retouch add circle 0.42 0.31 0.004
bayerz edit photo.ORF retouch remove 1
```

Ogni cambiamento è una voce della cronologia. Quelli di uno stesso comando vengono salvati tutti
insieme, o nessuno.
