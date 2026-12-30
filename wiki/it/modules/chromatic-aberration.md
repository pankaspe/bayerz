# Aberrazione cromatica

Elimina i bordi colorati lasciati dall'obiettivo: quelli rossi e blu verso gli angoli, e quelli
viola sui contorni scuri in controluce.

**Nella camera oscura:** SVILUPPO, dentro **Sensore** (Raw) · **Chiave** `chromatic_aberration` · una volta sola · attiva dall'inizio · senza maschera

## Cosa fa

Un obiettivo piega ogni colore della luce in modo un po' diverso, e questo provoca due tipi di
difetti:

- L'aberrazione cromatica **laterale** compare perché l'obiettivo disegna le immagini rossa e blu un
  po' più grandi o più piccole di quella verde. Al centro non si nota, ma verso gli angoli ogni
  contorno ha un bordo colorato da un lato (rosso, ciano) e del colore opposto dall'altro (blu,
  giallo). Bayerz misura **sulla foto stessa** di quanto si sono spostati il rosso e il blu, e li
  riallinea al verde prima che i colori vengano completati. Non c'è nulla da regolare, e una foto
  senza spostamento resta com'è.
- Le **frange viola** (aberrazione cromatica longitudinale) compaiono perché il blu e il rosso vanno
  a fuoco un po' prima o un po' dopo il verde. I contorni scuri contro una luce forte, come i rami
  contro il cielo o il telaio di una finestra, prendono un bordo viola o magenta, anche al centro
  dell'inquadratura e soprattutto a tutta apertura. In questo caso nulla si è spostato, quindi non
  c'è nulla da riallineare, e Bayerz rende grigio il bordo.

## Quando usarla

Lasciale attive entrambe. **Aberrazione cromatica** richiede pochissimo tempo, e se l'obiettivo non
ne ha bisogno non fa nulla. Imposta **Frange viola** su **Alto** se al 100 % vedi ancora dei bordi
sui rami o sui contorni in controluce. Mettila su **Spento** quando il viola sta bene proprio
accanto a un contorno netto, come in un fiore viola illuminato da dietro su uno sfondo scuro.

## Controlli

Nella camera oscura sono linee della riga **Sensore** in SVILUPPO.

| Controllo | Chiave | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- | --- |
| Aberrazione cromatica | `lateral` | attiva, spenta | attiva | Riallinea il rosso e il blu al verde, con lo spostamento misurato sulla foto |
| Frange viola | `fringe` | Spento, Basso, Alto | Basso | Basso rende grigi i contorni viola e magenta sui bordi forti; Alto agisce anche sui bordi più deboli e su una gamma di tonalità più ampia |

I DNG lineari e gli small raw delle fotocamere sono già demosaicizzati, quindi non hanno fotositi
rossi e blu separati da spostare e **Aberrazione cromatica** non viene usata. **Frange viola**
funziona come sempre. Su un sensore monocromatico nessuna delle due serve. In questi casi lo leggi
nelle righe del pannello.

## Come funziona

**Come viene misurato lo spostamento.** Bayerz esamina 140 riquadri dei dati del sensore,
distribuiti su tutta la foto. In ogni riquadro con abbastanza dettaglio confronta i pixel rossi con
il verde circostante e cerca il piccolo spostamento che li fa coincidere meglio (il rosso del
riquadro può essere più chiaro o più scuro del verde, quindi funziona anche con i soggetti
colorati). Poi ripete tutto per il blu.

A quel punto cerca un'unica descrizione dell'inquadratura che vada bene per tutti i riquadri: una
piccola traslazione, più un ingrandimento che cambia dal centro agli angoli, che è il modo in cui si
comporta un obiettivo. Lo fa in sei passaggi, e in ognuno dà meno peso ai riquadri che non
concordano con gli altri (un bordo colorato, qualcosa che si è mosso). Se i riquadri concordi sono
meno di dieci, o se lo spostamento è ovunque inferiore a un decimo di pixel, non corregge nulla. Uno
spostamento tra 6 e 8 pixel viene accettato solo se concorda un terzo dei riquadri, uno più grande
mai. Su una foto da 20 MP ci vogliono circa 20 ms, una volta per foto.

**Come vengono riallineati rosso e blu.** Ogni pixel rosso e blu prende il valore che il suo colore
ha nel punto in cui l'obiettivo ha spostato la sua luce. Quel valore è il verde di quel punto
(completato lungo i contorni) più la differenza tra il colore e il verde, che varia lentamente e si
può quindi completare tra i pixel dello stesso colore. Il verde porta il dettaglio e non viene mai
toccato. Tutto questo avviene prima della demosaicizzazione, che così lavora su colori già
allineati.

**Frange viola.** Dopo la demosaicizzazione, i pixel con una tonalità tra il viola e il magenta
vengono resi grigi, conservandone la luminosità. L'intensità dipende da quanto sono viola e dal
contrasto che hanno intorno, cioè dalla differenza in stop tra il pixel più chiaro e il più scuro
nelle immediate vicinanze. Un oggetto viola in una luce uniforme non ha quel contrasto, quindi
conserva il suo colore, e il blu di un cielo non rientra tra le tonalità interessate. Basso comincia
ad agire da 2 stop di contrasto e arriva al massimo a 3,5; Alto va da 1,2 a 2,5, su una gamma di
tonalità un po' più ampia.

Sulla scheda grafica le due correzioni insieme richiedono circa 7 ms su una foto da 20 MP (più 20 ms
per misurare lo spostamento, una volta per foto). Senza scheda grafica, circa 0,17 s.

## Il suo posto nella pipeline

La correzione laterale lavora sui dati del sensore, dopo le [alte luci](highlights.md) e prima della
[riduzione rumore raw](denoise.md) e della [demosaicizzazione](demosaic.md). Le frange viola vengono
corrette subito dopo i falsi colori. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```sh
bayerz analyze photo.orf            # "lens: red and blue shifted by 1.88 px at most …"
bayerz edit photo.orf set chromatic_aberration.fringe=high
bayerz render photo.orf -o photo.jpg --set chromatic_aberration.lateral=false
bayerz edit photo.orf set chromatic_aberration.enabled=false   # spente entrambe
```
