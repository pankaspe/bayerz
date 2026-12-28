# Cose che abbiamo imparato

Brevi appunti dal lavoro su Bayerz, i più recenti per primi.

## Guardare un'altra volta costa meno di un modello sbagliato

*Dicembre 2026, obiettivi Panasonic.* Panasonic scrive la distorsione dell'obiettivo in un campo di cui non esiste una descrizione pubblica. Abbiamo trovato la formula confrontandoci con ciò che fa il convertitore di Adobe sui corpi più vecchi, e i due concordano entro un decimo di pixel. Su GH5 Mark II, GH6, GH7, G9 Mark II e S5 il
convertitore lascia la distorsione. Non l'abbiamo copiato. Abbiamo confrontato con i JPEG delle fotocamere, e l'immagine corretta si sovrappone molto meglio. Vedi [Obiettivo](../modules/lens.md).

## Chiedere fotogrammi non è mostrarli

*Dicembre 2026, il visualizzatore.* Aprire una foto in grande andava a scatti. L'animazione chiedeva il fotogramma successivo a ogni fotogramma, e la finestra ne preparava sedici prima di mostrarne uno. Ora dice quando vuole svegliarsi, e se ne prepara uno per ognuno mostrato.

## Una scheda grafica te la possono togliere

*Dicembre 2026, la Intel UHD 620 di un portatile.* Lì ogni foto a dimensione piena falliva. Il sistema riavvia quella scheda quando un solo lavoro la occupa per più di 640 millisecondi, e noi le mandavamo tutto lo sviluppo in una volta. Ora Bayerz manda il lavoro in piccole parti, e prosegue con il processore se perde la scheda.

## Il numero migliore era la foto peggiore

*Dicembre 2026, [riduzione rumore raw](../modules/denoise.md).* Una prima versione era stata messa a punto guardando solo il rapporto tra segnale e rumore. Le misure erano buone e l'aspetto impastato, con degli scalini lungo i bordi. L'abbiamo ricostruita su gruppi di quattro fotositi, così i colori di un punto vengono
ammorbiditi insieme, e l'abbiamo giudicata a occhio al 100 %.

## Contare un livello alla volta

*Novembre 2026, la OM-1.* Credevamo che il sensore smettesse di essere lineare dal livello 4000, perché i valori sopra erano troppi. Contati tutti insieme lo erano. Contati livello per livello sono uniformi fino a 4085, poi arrivano i fotositi bruciati, sparpagliati dal loro stesso rumore. La piega non c'è mai stata. Ora per la OM-1
la luce si considera bruciata da 4080.
