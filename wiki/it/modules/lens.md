# Obiettivo

Annulla la distorsione dell'obiettivo e i suoi angoli più scuri, come la fotocamera li ha registrati nel file: linee dritte, luce uniforme, bordi tagliati come nel JPEG della fotocamera.

**Nella camera oscura:** SVILUPPO, riga **Obiettivo** (Raw) · **Chiave** `lens` · una volta sola · attivo dall'inizio · senza maschera

## Che cosa fa

Gli obiettivi piccoli, soprattutto gli zoom e i grandangoli fissi del Micro Quattro Terzi, sono progettati per essere corretti dalla fotocamera: l'obiettivo piega un po' le linee dritte (a **barilotto**, con le linee che si gonfiano verso l'esterno,
o a **cuscinetto**, verso l'interno) e lascia gli angoli più scuri (**vignettatura**). La fotocamera conosce il suo obiettivo, e scrive in ogni file RAW come annullare entrambe le cose. Il suo JPEG è fatto con quei numeri; Bayerz legge gli stessi
numeri e fa lo stesso.

- **Distorsione**: ogni punto della foto viene preso da dove l'obiettivo l'ha disegnato. Annullare un barilotto tira gli angoli verso l'esterno, quindi l'immagine della fotocamera viene tagliata un po', esattamente quanto il suo JPEG: niente bordi
  vuoti, niente bordi stirati. Su una OM-1 con il 17 mm f/1,8 gli angoli si spostano di circa 250 px.
- **Vignettatura**: la luce viene alzata verso gli angoli di quanto l'obiettivo l'ha abbassata, circa 1,9 EV agli angoli per il 17 mm a f/1,8. Quando la fotocamera ha già reso uniforme la luce per conto suo (la sua compensazione dell'ombreggiatura),
  il file lo dice e non si fa altro.

Non si tira a indovinare niente: un file che non registra né l'una né l'altra resta com'è, e la riga lo dice.

## Quando usarlo

Lascialo attivo. Spegni **Distorsione** per una foto di cui ti piacciono le linee curve (un effetto fisheye, uno scatto di architettura che correggerai a mano), o per vedere tutta l'inquadratura registrata dal sensore. Spegni **Vignettatura** quando
vuoi la caduta di luce naturale dell'obiettivo, o aggiungi sopra una [vignetta](vignette.md) per averne una più forte.

## Controlli

| Controllo | Chiave | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- | --- |
| Distorsione | `distortion` | attiva, spenta | attiva | Le linee dritte tornano dritte, con i bordi tagliati come fa la fotocamera |
| Vignettatura | `vignetting` | attiva, spenta | attiva | La luce degli angoli alzata di quanto l'obiettivo li ha scuriti |

Sotto gli interruttori, una riga dice che cosa registra il file: entrambe, una sola, o niente.

## Come funziona

**Che cosa dice il file.** Le fotocamere Olympus e OM System scrivono la distorsione come tre coefficienti e una scala: un punto a distanza r dal centro dell'immagine corretta (misurata in mezze diagonali) si trova a s·r·(1 + k1(sr)² + k2(sr)⁴ +
k3(sr)⁶) in quella registrata. Il risultato di Bayerz è stato confrontato con i JPEG della fotocamera a 17 mm e 61 mm: i due coincidono ovunque entro mezzo pixel. La vignettatura è data da sedici guadagni dal centro all'angolo; Bayerz ci fa passare
una curva morbida.

Le fotocamere **Panasonic** scrivono la distorsione al contrario, a modo loro: un punto dell'immagine registrata a distanza u dal centro del sensore (misurata nelle mezze diagonali del sensore) si trova a scala·u·(1 + a·u² + b·u⁴ + c·u⁶) in quella
corretta, con un interruttore che dice se applicarla. Bayerz la rovescia nella forma qui sopra quando legge il file (entro un decimo di pixel). Il risultato concorda entro 0,1 px con ciò che il convertitore DNG di Adobe scrive per gli stessi file, e
la foto si sovrappone al JPEG della fotocamera su GH5, GH5 Mark II, GH6 e GH7: il convertitore di Adobe lascia i corpi più nuovi senza correzione, Bayerz no. I file Panasonic non registrano la vignettatura.

Le fotocamere **Sony** scrivono una tabella: di quanto si sposta ogni anello della foto, dal centro all'angolo. L'immagine viene poi ingrandita finché non si vede nessun bordo vuoto, come fa la fotocamera per il suo JPEG. Sony scrive una tabella anche
per la vignettatura, ma nel suo RAW quella luce è già uniforme, quindi si annulla solo la distorsione.

I file CR2 e CR3 di **Canon** contengono, per l'obiettivo montato, curve di pochi valori dal centro a oltre l'angolo: quanta luce resta a ogni distanza, e di quanto è registrato fuori posto un punto che si trova lì. Accanto c'è ciò che la fotocamera ha
fatto con il suo JPEG: quali correzioni erano attive, e quanto di ognuna (gli angoli sono spesso alzati del 70 % di ciò che l'obiettivo ha perso). Bayerz fa le stesse, nella stessa misura. Con la **correzione della distorsione** spenta nel menu della
fotocamera, la foto si apre con la sua distorsione, com'è il JPEG della fotocamera. Nessuno documenta questi numeri: sono stati ricavati misurando i JPEG delle fotocamere, e su 15 foto EOS con 15 obiettivi i due coincidono entro uno o due pixel, a meno
di uno zoom fino allo 0,3 %. I corpi più vecchi (da 20D a 40D, da 350D a 450D, 1000D) non registrano niente.

Le compatte **PowerShot** correggono sempre. Dalla G16 e dalla S120 in poi, Bayerz annulla quasi tutta la loro distorsione; alla focale più corta di alcune (G7 X Mark III, G9 X Mark II, G1 X Mark III) ne resta un po' vicino agli angoli. Le più vecchie
(da G9 a G15, da S95 a S110, SX50) si aprono senza correzione.

Le fotocamere **Nikon** Z scrivono tre coefficienti e un interruttore che dice se la fotocamera corregge l'obiettivo: un punto a distanza r dal centro dell'immagine corretta (1 all'angolo) si trova a r·(1 + a·r² + b·r³ + c·r⁴) in quella registrata. Il
risultato concorda entro un pixel con ciò che scrive il convertitore DNG di Adobe, su 25 foto con quattro obiettivi. Le reflex, la serie 1 e le Coolpix non registrano niente che Bayerz possa usare: le loro foto si aprono senza correzione.

I file RAF di **Fujifilm** portano due tabelle di valori a nove o più distanze dal centro: di quanti centesimi un punto è registrato più in fuori di dove dovrebbe, nel posto in cui è registrato, e quanta luce resta lì. Bayerz ci adatta le curve qui
sopra. Sui corpi GFX il risultato è stato confrontato con i JPEG delle fotocamere.

File **Pentax** e **Samsung**: Bayerz non legge ciò che dicono dell'obiettivo. Le loro foto si aprono senza correzione.

I **file DNG** (droni, telefoni, file usciti da un convertitore) portano le stesse correzioni come **opcode**, piccole istruzioni che il file chiede di eseguire a chi lo legge. Bayerz esegue queste:

- **WarpRectilinear**: la distorsione, intorno al centro ottico dell'obiettivo, che può non essere il centro del ritaglio. I suoi termini radiali diventano la distorsione qui sopra (per un file che ne dà una per colore, quella del verde).
- **FixVignetteRadial**: la vignettatura come una curva a partire da quel centro.
- **GainMap** dopo la demosaicizzazione: una griglia di guadagni stesa sulla foto, una per colore, che rende uniforme la luce punto per punto e toglie la dominante che alcuni obiettivi lasciano negli angoli (i droni DJI alzano gli angoli fino a 2,6
  volte, il blu più del rosso). L'interruttore Vignettatura la spegne con il resto.

Gli opcode che un DNG chiede prima della demosaicizzazione (fotositi difettosi da riempire, le mappe di guadagno di un telefono per ogni fotosito colorato, tabelle e curve) non sono correzioni dell'obiettivo: vengono sempre eseguiti, quando il file viene
letto.

**Un solo ricampionamento.** La correzione è l'ultimo passo della prima metà della pipeline, subito dopo la demosaicizzazione: ogni pixel del risultato viene letto dall'immagine demosaicizzata nel punto in cui l'obiettivo l'ha messo, e lo stesso passo la
porta anche alla dimensione dello schermo, così la foto viene ricampionata una volta sola. A dimensione piena la lettura è nitida (una curva di Catmull-Rom, tenuta entro i quattro pixel più vicini così non crea mai aloni); in piccolo, fa la media di più
punti distribuiti sul pixel. Una vista ingrandita sviluppa intorno a sé tanto sensore in più quanto ne serve alla deformazione, quindi è uguale allo stesso punto nella foto intera.

**Il contagocce del bilanciamento del bianco** legge la zona che indichi nella foto corretta, dove l'ha messa l'obiettivo.

Sulla scheda grafica costa circa 4,4 ms su una foto da 20 MP; sul processore circa 0,2 s.

## Il suo posto nella pipeline

Dopo la [demosaicizzazione](demosaic.md) e le sue frange viola, prima del [bilanciamento del bianco](white-balance.md). Tutto ciò che viene dopo, maschere comprese, lavora sulla foto corretta. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```sh
bayerz analyze photo.orf            # "distortion: barrel, corners moved 247.0 px …"
                                    # "falloff:    corners raised 1.85 EV …"
bayerz edit photo.orf set lens.distortion=false
bayerz render photo.orf -o photo.jpg --set lens.enabled=false   # spente entrambe
```

Oggi funziona con i file RAW di Olympus e OM System (ORF), Panasonic (RW2), Sony (ARW, distorsione), Canon (CR2, CR3), Nikon Z (NEF, distorsione) e Fujifilm (RAF), e con i file DNG che portano gli opcode qui sopra (tra cui quelli dei droni DJI). I file
di altre fotocamere registrano le loro correzioni in modo diverso; arriveranno.
