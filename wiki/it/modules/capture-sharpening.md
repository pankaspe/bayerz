# Nitidezza di acquisizione

Recupera la leggera morbidezza che l'obiettivo e il sensore danno a ogni foto, senza aloni e senza rendere nitido il rumore.

**Nella camera oscura:** SVILUPPO (Dettaglio) · **Chiave** `capture_sharpening` · una volta sola · attiva finché non la spegni · senza maschera

## Che cosa fa

Ogni foto esce dalla fotocamera un po' morbida. L'obiettivo non è mai perfetto, molti sensori hanno un filtro che sfoca appena di proposito, e anche la demosaicizzazione ammorbidisce un po'. La nitidezza di acquisizione stima quella sfocatura e la
annulla. Restituisce la nitidezza che c'era davanti all'obiettivo; non inventa dettagli, e non è la nitidezza forte e creativa che aggiungeresti per una stampa.

## Quando usarla

- **Lasciala attiva.** Con i valori predefiniti va bene per quasi tutte le fotocamere e gli obiettivi, e legge da sola quanto è morbida ogni foto.
- **Spegnila** (con l'interruttore nel titolo del modulo) per confrontare, o per una foto morbida di proposito.
- **Imposta Raggio a mano** quando la lettura fatta sulla foto non ti convince: più alto per un obiettivo più morbido o una fotocamera più vecchia, più basso per un obiettivo molto nitido su un sensore senza filtro che sfoca. Muoverlo spegne Raggio
  automatico.
- **Abbassa Quantità** se le texture fini (capelli, erba) sembrano dure.

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Quantità (`amount`) | da 0 a 200 % | 100 % | Quanta della nitidezza persa viene restituita. 100 % è tutta quella che indica il modello; 200 % il doppio. |
| Raggio (`radius`) | da 0,3 a 1,5 px | 0,7 | Quanto è morbido lo scatto: la dimensione della sfocatura, in pixel. Da 0,5 a 0,8 va bene per quasi tutte le fotocamere. Usato quando Raggio automatico è spento, o quando la foto ha troppo pochi punti nitidi da leggere. |
| Raggio automatico (`auto_radius`) | attivo o spento | attivo | Legge quanto è morbido lo scatto dai punti di luce più nitidi della foto. Impostare Raggio lo spegne. |
| Iterazioni (`iterations`), avanzato | da 1 a 20 | 10 | I passi della deconvoluzione: di più recuperano meglio una sfocatura forte, e rendono più nitido il rumore. |
| Soglia (`threshold`), avanzato | da 0 a 10 | 1 | Il contrasto locale sotto il quale non si rende nitido niente, così le zone uniformi come un cielo tengono il loro rumore com'è. 0 rende nitido tutto. |

## Nessuna maschera

La nitidezza di acquisizione non prende maschere: corregge tutta la foto, come l'obiettivo l'ha ammorbidita. Per rendere nitida una parte, usa una [Nitidezza](sharpen.md) con maschera. Una modifica fatta prima della 0.11.9 con una maschera qui la
conserva; la parte Maschera lo dice, e la sua × la toglie.

## Come funziona

La sfocatura è descritta come una piccola gaussiana. Con **Raggio automatico**, Bayerz ne misura la dimensione sulla foto grezza prima che qualunque altra cosa la tocchi: cerca minuscoli punti di luce (un riflesso su un sasso, una stella, un granello di
neve) sui fotositi verdi, e legge quanto in fretta ognuno si spegne verso i vicini. Il 2 % più nitido di quei punti dà il raggio, tra 0,4 e 1 pixel. Una foto con meno di 100 punti così (uno sfondo sfocato, un cielo uniforme) usa invece Raggio. La lettura
costa circa 7 ms per una foto da 20 megapixel. `bayerz analyze` mostra che cosa è stato letto. Sui sensori X-Trans di Fujifilm solo un fotosito su nove può essere il centro di un punto così, quindi le foto che ne hanno troppo pochi sono più comuni. Sui DNG
lineari, sugli small raw e sui sensori monocromatici non c'è un mosaico da leggere: si usa Raggio, e l'interruttore non compare.

Bayerz annulla la sfocatura con una **deconvoluzione** (Richardson-Lucy, dieci passi se Iterazioni non dice altro) sulla sola luminosità, così i colori non si spostano e non compaiono frange colorate. Tre protezioni la tengono pulita:

- dove il contrasto locale è sotto la soglia, non cambia niente: il rumore delle zone uniformi non diventa più nitido;
- un colore quasi senza luminosità, come un blu scuro più puro di quanto qualunque schermo possa mostrare, resta com'è;
- un pixel non esce mai dai valori dei suoi otto vicini: niente aloni chiari o scuri lungo i bordi.

Lavora sulla luce della scena, quindi il risultato non dipende dalla tua esposizione. Sulla scheda grafica costa circa 37 ms per una foto da 20 megapixel.

È la prima di tre nitidezze. Il modulo [Nitidezza](sharpen.md) dà mordente all'immagine formata, e `bayerz render --sharpen-for` rende nitida un'esportazione per la sua dimensione finale.

## Il suo posto nella pipeline

Dopo i [bilanciamenti del bianco](white-balance.md) con maschera, prima delle [esposizioni](exposure.md) con maschera. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF off capture_sharpening       # senza
bayerz edit photo.ORF set capture_sharpening.radius=0.9      # a mano: Raggio automatico si spegne
bayerz edit photo.ORF set capture_sharpening.auto_radius=true # di nuovo quello della foto
bayerz analyze photo.ORF                                       # il raggio letto dalla foto
bayerz render photo.ORF -o test.jpg --set capture_sharpening.amount=150   # prova, senza salvare
```
