# Nitidezza di acquisizione

Compensa la leggera morbidezza che obiettivo e sensore danno a ogni foto, senza aloni e senza
accentuare il rumore.

**Nella camera oscura:** SVILUPPO (Dettaglio) · **Chiave** `capture_sharpening` · una volta sola · attiva finché non la spegni · senza maschera

## Cosa fa

Ogni foto esce dalla fotocamera leggermente morbida. Nessun obiettivo è perfetto, molti sensori
hanno un filtro che sfoca un poco di proposito, e la demosaicizzazione ci aggiunge del suo. La
nitidezza di acquisizione stima questa sfocatura e la elimina, restituendoti la nitidezza che c'era
davanti all'obiettivo. Non inventa dettagli, ed è molto più delicata della nitidezza creativa che
potresti aggiungere per una stampa.

## Quando usarla

- **Lasciala attiva.** I valori predefiniti vanno bene per quasi tutte le fotocamere e gli
  obiettivi, e il modulo capisce da solo quanto è morbida ogni foto.
- **Spegnila** (con l'interruttore nel titolo del modulo) per confrontare, o per una foto
  volutamente morbida.
- **Imposta Raggio a mano** se il valore letto dalla foto non ti convince. Alzalo per un obiettivo
  più morbido o una fotocamera più vecchia, abbassalo per un obiettivo molto nitido su un sensore
  senza filtro di sfocatura. Quando lo muovi, Raggio automatico si spegne.
- **Abbassa Quantità** se le texture fini, come capelli o erba, sembrano troppo dure.

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Quantità (`amount`) | da 0 a 200 % | 100 % | Quanta della nitidezza persa viene restituita. 100 % è il valore stimato dal modulo, 200 % il doppio. |
| Raggio (`radius`) | da 0,3 a 1,5 px | 0,7 | Quanto è morbido lo scatto, cioè la dimensione della sfocatura in pixel. Da 0,5 a 0,8 va bene per quasi tutte le fotocamere. Viene usato quando Raggio automatico è spento, o quando nella foto ci sono troppo pochi punti nitidi. |
| Raggio automatico (`auto_radius`) | attivo o spento | attivo | Misura quanto è morbido lo scatto dai punti di luce più nitidi della foto. Se imposti Raggio, si spegne. |
| Iterazioni (`iterations`), avanzato | da 1 a 20 | 10 | I passaggi della deconvoluzione. Aumentandoli si recupera meglio una sfocatura forte, ma si accentua di più il rumore. |
| Soglia (`threshold`), avanzato | da 0 a 10 | 1 | Il contrasto locale sotto il quale la foto non viene toccata, così il rumore delle zone uniformi, come un cielo, resta com'è. Con 0 agisce ovunque. |

## Nessuna maschera

La nitidezza di acquisizione non ha maschere, perché l'obiettivo ha ammorbidito tutta la foto e la
correzione vale per tutta. Se vuoi più nitidezza solo in una zona, usa [Nitidezza](sharpen.md) con
una maschera. Le modifiche fatte prima della 0.11.9 con una maschera in questo modulo la conservano:
lo segnala la parte Maschera, e con la sua × la elimini.

## Come funziona

La sfocatura è descritta come una piccola gaussiana. Con **Raggio automatico** Bayerz ne misura la
dimensione sui dati del sensore, prima di qualsiasi altra elaborazione. Cerca minuscoli punti di
luce sui fotositi verdi (un riflesso su un sasso, una stella, un granello di neve) e legge quanto
rapidamente sfumano nei pixel vicini. Il raggio, tra 0,4 e 1 pixel, viene dal 2 % più nitido di
questi punti. Per una foto da 20 megapixel ci vogliono circa 7 ms, e con `bayerz analyze` puoi
vedere il risultato.

Se in una foto questi punti sono meno di 100, come può succedere con uno sfondo sfocato o un cielo
uniforme, viene usato il valore di Raggio. Capita più spesso sui sensori X-Trans di Fujifilm, dove
solo un fotosito su nove può essere il centro di un punto adatto. Nei DNG lineari, negli small raw e
nei sensori monocromatici non c'è un mosaico da leggere, quindi si usa sempre Raggio e
l'interruttore non compare.

La sfocatura viene poi eliminata con una **deconvoluzione** (Richardson-Lucy, in dieci passaggi se
non cambi Iterazioni). Lavora solo sulla luminosità, quindi i colori non si spostano e non compaiono
bordi colorati. Tre accorgimenti mantengono pulito il risultato:

- dove il contrasto locale è sotto la soglia non cambia nulla, così il rumore delle zone uniformi
  non viene accentuato;
- un colore quasi senza luminosità, come un blu scuro più puro di quanto uno schermo possa mostrare,
  resta com'è;
- nessun pixel supera i valori dei suoi otto vicini, il che evita aloni chiari o scuri lungo i
  contorni.

Lavora sulla luce della scena, quindi il risultato non dipende dall'esposizione che hai scelto.
Sulla scheda grafica richiede circa 37 ms per una foto da 20 megapixel.

Bayerz può intervenire sulla nitidezza in tre momenti, e questo è il primo. Il modulo
[Nitidezza](sharpen.md) rende più incisa l'immagine finita, mentre `bayerz render --sharpen-for`
adatta la nitidezza di un'esportazione alla sua dimensione finale.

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
