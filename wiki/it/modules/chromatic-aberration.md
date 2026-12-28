# Aberrazione cromatica

Toglie le frange di colore che lascia un obiettivo: i bordi rossi e blu verso gli angoli, e i contorni viola sui bordi scuri contro una luce forte.

**Nella camera oscura:** SVILUPPO, dentro **Sensore** (Raw) · **Chiave** `chromatic_aberration` · una volta sola · attiva dall'inizio · senza maschera

## Che cosa fa

Un obiettivo piega ogni colore della luce in modo un po' diverso. Ne nascono due tipi di frange:

- L'aberrazione cromatica **laterale**: l'obiettivo disegna l'immagine rossa e quella blu un po' più grandi o più piccole di quella verde. Al centro non si vede niente; verso gli angoli ogni bordo prende un contorno colorato da un lato
  (rosso, ciano) e il suo opposto dall'altro (blu, giallo). Bayerz legge di quanto sono spostati il rosso e il blu **dalla foto stessa** e li riporta sopra il verde, prima che i colori vengano completati. Non c'è niente da regolare: è
  attiva, e una foto senza spostamento resta com'è.
- Le **frange viola** (aberrazione cromatica longitudinale): il blu e il rosso vanno a fuoco un po' prima o dopo il verde, quindi i bordi scuri contro una luce forte (rami contro il cielo, il telaio di una finestra) prendono un contorno
  viola o magenta, anche al centro dell'inquadratura e soprattutto a tutta apertura. Non è uno spostamento, quindi non si può riportare indietro: Bayerz rende grigio il contorno dov'è.

## Quando usarla

Lasciale attive entrambe. **Aberrazione cromatica** non costa quasi niente e non fa niente quando l'obiettivo non ne ha bisogno. Porta **Frange viola** su **Alto** quando al 100 % si vedono ancora contorni sui rami o sui bordi in
controluce; mettila su **Spento** per una foto in cui il viola sta di proposito proprio accanto a bordi forti (un fiore viola su uno sfondo scuro, illuminato da dietro).

## Controlli

Nella camera oscura sono linee della riga **Sensore** in SVILUPPO.

| Controllo | Chiave | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- | --- |
| Aberrazione cromatica | `lateral` | attiva, spenta | attiva | Il rosso e il blu riallineati al verde, con lo spostamento letto dalla foto |
| Frange viola | `fringe` | Spento, Basso, Alto | Basso | Basso rende grigi i contorni viola e magenta sui bordi forti; Alto prende anche i bordi più deboli e una gamma di tonalità più ampia |

Sui DNG lineari e sugli small raw delle fotocamere, già demosaicizzati, **Aberrazione cromatica** non viene usata: non ci sono più fotositi rossi e blu separati da spostare. **Frange viola** funziona come sempre. Su un sensore
monocromatico nessuna delle due ha niente da fare. Le righe lo dicono.

## Come funziona

**Leggere lo spostamento.** Sui dati grezzi del sensore vengono letti 140 riquadri distribuiti su tutta la foto, da un bordo all'altro. In ogni riquadro con abbastanza dettaglio i pixel rossi vengono confrontati con il verde che hanno
intorno: quale piccolo spostamento del verde lo fa coincidere meglio con il rosso (lasciando che il rosso del riquadro sia più chiaro o più scuro del suo verde, così funziona anche con le cose colorate)? Lo stesso per il blu. Poi a tutti i
riquadri viene adattata una sola descrizione continua dell'intera inquadratura: una piccola traslazione più un ingrandimento che cambia dal centro agli angoli, che è ciò che fa un obiettivo. I riquadri in disaccordo con gli altri (un bordo
colorato, qualcosa che si è mosso) contano meno a ognuno dei sei passaggi. Con meno di dieci riquadri d'accordo, o uno spostamento ovunque sotto un decimo di pixel, non viene corretto niente. A uno spostamento tra 6 e 8 pixel si crede solo
quando è d'accordo un terzo dei riquadri; a uno più grande mai. Su una foto da 20 MP la lettura richiede circa 20 ms, una volta per foto.

**Riportare indietro rosso e blu.** Ogni pixel rosso e blu del sensore prende poi il valore che il suo colore ha nel punto in cui l'obiettivo ha spostato la sua luce: il verde di quel punto (completato lungo i bordi) più la differenza del
colore dal verde, che cambia lentamente e viene completata tra i pixel di quel colore. Il verde, che porta il dettaglio, non viene mai toccato. Tutto questo avviene prima della demosaicizzazione, che così lavora su colori allineati.

**Frange viola.** Dopo la demosaicizzazione, ogni pixel la cui tonalità sta tra il viola e il magenta viene reso grigio (mantenendo la sua luminosità) in base a quanto è viola e al contrasto che ha intorno: la differenza tra il pixel più
chiaro e il più scuro entro pochi pixel, in stop. Un oggetto viola in una luce uniforme non ha quel contrasto intorno e tiene il suo colore; il blu di un cielo è fuori dalle tonalità delle frange. Basso conta il contrasto da 2 stop, del tutto
da 3,5; Alto da 1,2 a 2,5, su una gamma di tonalità un po' più ampia.

Sulla scheda grafica le due insieme costano circa 7 ms su una foto da 20 MP (più 20 ms per leggere lo spostamento, una volta per foto); senza, circa 0,17 s.

## Il suo posto nella pipeline

La correzione laterale lavora sui dati grezzi dopo le [alte luci](highlights.md), prima della [riduzione rumore raw](denoise.md) e della [demosaicizzazione](demosaic.md); le frange viola subito dopo i falsi colori della demosaicizzazione.
Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```sh
bayerz analyze photo.orf            # "lens: red and blue shifted by 1.88 px at most …"
bayerz edit photo.orf set chromatic_aberration.fringe=high
bayerz render photo.orf -o photo.jpg --set chromatic_aberration.lateral=false
bayerz edit photo.orf set chromatic_aberration.enabled=false   # spente entrambe
```
