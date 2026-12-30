# Cose che abbiamo imparato

Brevi appunti dal lavoro su Bayerz, a partire dai più recenti.

## Meglio ricontrollare che fidarsi di un modello sbagliato

*Dicembre 2026, obiettivi Panasonic.* Panasonic scrive la distorsione dell'obiettivo in un campo di
cui non esiste una descrizione pubblica. Abbiamo ricavato la formula dal confronto con quello che fa
il convertitore di Adobe sui corpi più vecchi, e i due risultati concordano entro un decimo di
pixel. Su GH5 Mark II, GH6, GH7, G9 Mark II e S5, però, il convertitore non corregge la distorsione.
Prima di fare lo stesso abbiamo confrontato con i JPEG delle fotocamere, e la nostra immagine
corretta si sovrappone molto meglio, quindi Bayerz corregge anche quei corpi. Vedi
[Obiettivo](../modules/lens.md).

## Troppi fotogrammi preparati, uno solo mostrato

*Dicembre 2026, il visualizzatore.* L'apertura di una foto in grande andava a scatti. A ogni
fotogramma l'animazione chiedeva quello successivo, e la finestra finiva per prepararne sedici prima
di mostrarne uno. Ora l'animazione indica quando le serve il prossimo, e la finestra ne prepara uno
per ogni fotogramma mostrato.

## Quando il sistema ti toglie la scheda grafica

*Dicembre 2026, la Intel UHD 620 di un portatile.* Su questo portatile tutte le foto a dimensione
piena fallivano. Il sistema riavvia quella scheda quando un singolo lavoro supera i 640
millisecondi, e noi le mandavamo l'intero sviluppo in una volta. Ora Bayerz manda il lavoro in
piccole parti, e se la scheda viene persa continua sul processore.

## Le misure migliori, la foto peggiore

*Dicembre 2026, [riduzione rumore raw](../modules/denoise.md).* Avevamo messo a punto una prima
versione guardando solo il rapporto tra segnale e rumore. Le misure erano buone, ma le foto
sembravano impastate, con degli scalini lungo i bordi. L'abbiamo ricostruita su gruppi di quattro
fotositi, così i colori di uno stesso punto vengono ammorbiditi insieme, e questa volta l'abbiamo
giudicata a occhio al 100 %.

## Contare un livello alla volta

*Novembre 2026, la OM-1.* Pensavamo che il sensore smettesse di essere lineare al livello 4000,
perché sopra c'erano troppi valori. Era vero contandoli tutti insieme. Contandoli livello per
livello, erano uniformi fino a 4085, seguiti dai fotositi bruciati, sparpagliati dal loro stesso
rumore. Il sensore era sempre stato lineare. Ora Bayerz considera bruciata la OM-1 da 4080 in su.
