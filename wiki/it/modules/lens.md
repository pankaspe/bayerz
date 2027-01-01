# Obiettivo

Corregge la distorsione e gli angoli scuri dell'obiettivo con i dati che la fotocamera ha registrato
nel file: linee dritte, luce uniforme e la stessa inquadratura del JPEG della fotocamera.

**Nella camera oscura:** SVILUPPO, riga **Obiettivo** (Raw) · **Chiave** `lens` · una volta sola · attivo dall'inizio · senza maschera

## Cosa fa

Molti obiettivi piccoli, soprattutto gli zoom e i grandangoli fissi del Micro Quattro Terzi, sono
progettati per essere corretti dalla fotocamera. Da soli piegano leggermente le linee dritte (verso
l'esterno nella distorsione a **barilotto**, verso l'interno in quella a **cuscinetto**) e lasciano
gli angoli più scuri (**vignettatura**). La fotocamera sa quale obiettivo è montato, e in ogni file
RAW scrive come correggere entrambe le cose. Usa quei numeri per creare il suo JPEG, e Bayerz usa
gli stessi.

- **Distorsione**: ogni punto della foto viene preso da dove l'ha disegnato l'obiettivo. Correggere
  un barilotto porta gli angoli verso l'esterno, quindi l'immagine viene rifilata leggermente,
  esattamente quanto nel JPEG della fotocamera, senza bordi vuoti o stirati. Su una OM-1 con il 17
  mm f/1,8 gli angoli si spostano di circa 250 px.
- **Vignettatura**: la luce viene alzata verso gli angoli di quanto l'obiettivo l'ha abbassata, che
  per il 17 mm a f/1,8 è circa 1,9 EV. Se la fotocamera ha già reso uniforme la luce (con la sua
  compensazione dell'ombreggiatura), il file lo segnala e Bayerz non aggiunge altro.

Bayerz corregge solo quello che è registrato nel file. Se non c'è nessuna delle due cose, la foto
resta com'è e lo leggi nella riga.

## Quando usarlo

Lascialo attivo. Spegni **Distorsione** se in una foto ti piacciono le linee curve (un effetto
fisheye), se vuoi correggere a mano uno scatto di architettura, o per vedere tutta l'inquadratura
registrata dal sensore. Spegni **Vignettatura** se preferisci la caduta di luce naturale
dell'obiettivo; per un effetto più forte aggiungi una [vignetta](vignette.md).

## Controlli

| Controllo | Chiave | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- | --- |
| Distorsione | `distortion` | attiva, spenta | attiva | Raddrizza le linee e rifila i bordi come fa la fotocamera |
| Vignettatura | `vignetting` | attiva, spenta | attiva | Schiarisce gli angoli di quanto l'obiettivo li ha scuriti |

Una riga sotto gli interruttori indica cosa contiene il file: entrambe le correzioni, una sola o
nessuna.

## Come funziona

**Cosa contiene il file.** Le fotocamere **Olympus e OM System** scrivono la distorsione come tre
coefficienti e una scala. Un punto a distanza r dal centro dell'immagine corretta (misurata in mezze
diagonali) si trova a s·r·(1 + k1(sr)² + k2(sr)⁴ + k3(sr)⁶) in quella registrata. Abbiamo
confrontato il risultato di Bayerz con i JPEG della fotocamera a 17 mm e 61 mm, e coincidono ovunque
entro mezzo pixel. La vignettatura è scritta come sedici guadagni dal centro all'angolo, da cui
Bayerz ricava una curva morbida.

Le fotocamere **Panasonic** scrivono la distorsione al contrario. Un punto dell'immagine registrata
a distanza u dal centro del sensore (misurata nelle mezze diagonali del sensore) si trova a
scala·u·(1 + a·u² + b·u⁴ + c·u⁶) in quella corretta, e un interruttore indica se applicarla. Quando
legge il file, Bayerz la inverte nella forma descritta sopra, con un errore inferiore a un decimo di
pixel. Il risultato concorda entro 0,1 px con quello che il convertitore DNG di Adobe scrive per gli
stessi file, e la foto si sovrappone al JPEG della fotocamera su GH5, GH5 Mark II, GH6 e GH7. Il
convertitore di Adobe non corregge i corpi più nuovi, mentre Bayerz corregge anche quelli. I file
Panasonic non registrano la vignettatura.

Le fotocamere **Sony** scrivono una tabella che indica di quanto spostare ogni anello della foto,
dal centro all'angolo. L'immagine viene poi ingrandita finché non si vede più nessun bordo vuoto,
come fa la fotocamera per il suo JPEG. Esiste una tabella anche per la vignettatura, ma nei RAW di
Sony la luce è già stata resa uniforme, quindi Bayerz corregge solo la distorsione.

I file CR2 e CR3 di **Canon** contengono delle curve per l'obiettivo montato, fatte di pochi valori
dal centro a oltre l'angolo. Dicono quanta luce resta a ogni distanza, e di quanto è fuori posto un
punto registrato lì. Accanto c'è quello che la fotocamera ha fatto per il suo JPEG: quali correzioni
erano attive e in che misura (spesso gli angoli sono schiariti solo del 70 % di quanto ha tolto
l'obiettivo). Bayerz applica le stesse correzioni, nella stessa misura. Se nel menu della fotocamera
la **correzione della distorsione** era spenta, la foto si apre con la sua distorsione, come il JPEG
della fotocamera.

Canon non documenta questi numeri, quindi li abbiamo ricavati misurando i JPEG delle fotocamere. Su
15 foto EOS con 15 obiettivi i due risultati coincidono entro uno o due pixel, a parte un
ingrandimento fino allo 0,3 %. I corpi più vecchi (da 20D a 40D, da 350D a 450D, 1000D) non
registrano nulla.

Le compatte **PowerShot** correggono sempre l'obiettivo. Dalla G16 e dalla S120 in poi Bayerz
elimina quasi tutta la distorsione, anche se alla focale più corta di alcuni modelli (G7 X Mark III,
G9 X Mark II, G1 X Mark III) ne resta un po' vicino agli angoli. Quelle prima
(S95, S100, S110, G1 X) scrivono una curva più corta, e la foto si sovrappone al JPEG entro lo 0,1 %.
Quando una di queste fotocamere ha lasciato il suo JPEG senza correzione, come fanno la G11, la G12 e
la G15 alla focale più lunga, anche Bayerz lascia la foto com'è.

Le fotocamere **Nikon** Z scrivono tre coefficienti e un interruttore che indica se la fotocamera
corregge l'obiettivo. Un punto a distanza r dal centro dell'immagine corretta (1 all'angolo) si
trova a r·(1 + a·r² + b·r³ + c·r⁴) in quella registrata. Il risultato concorda entro un pixel con
quello che scrive il convertitore DNG di Adobe, su 25 foto con quattro obiettivi. Le reflex e la
serie 1 non registrano nulla che Bayerz possa usare, quindi le loro foto si aprono senza correzione.

Le **Coolpix** dalla B700 in poi (A1000, P950, P1000, P1100) scrivono invece una curva: a diciassette
distanze dal centro, di quanti centesimi è fuori posto un punto registrato lì. Rispetto ai JPEG delle
fotocamere la foto coincide entro lo 0,2 %. Le più vecchie (P330, P7700, P7800) non la scrivono, e si
aprono senza correzione.

I file RAF di **Fujifilm** contengono due tabelle con valori a nove o più distanze dal centro. Una
indica di quanti centesimi un punto è registrato troppo verso l'esterno, nel posto in cui è
registrato, e l'altra quanta luce resta lì. Bayerz ne ricava le curve descritte sopra. Sui corpi GFX
abbiamo confrontato il risultato con i JPEG delle fotocamere.

Le **Samsung** NX, la EX1 e la WB2000 scrivono due coefficienti, e quello che la fotocamera ha fatto per il
suo JPEG. Un punto a r pixel dal centro si trova a r·(1 + a·r² + b·r⁴) nell'immagine registrata. Su
NX10, NX300 e NX mini la foto si sovrappone al JPEG della fotocamera entro lo 0,1 %. Anche la NX1 e la
NX500 correggono i loro JPEG, ma non abbiamo trovato dove scrivono i numeri, quindi le loro foto si
aprono senza correzione.

Le **Pentax** scrivono dei numeri quando la correzione è attiva, ma non sappiamo ancora leggerli: abbiamo
una sola foto scattata così. Per ora queste foto si aprono senza correzione.

I **file DNG** (di droni, telefoni o convertitori) contengono le stesse correzioni sotto forma di
**opcode**, piccole istruzioni per il programma che legge il file. Bayerz esegue queste:

- **WarpRectilinear**: la distorsione, intorno al centro ottico dell'obiettivo, che può non
  coincidere con il centro del ritaglio. I suoi termini radiali diventano la distorsione descritta
  sopra (se il file ne dà una per ogni colore, viene usata quella del verde).
- **FixVignetteRadial**: la vignettatura, come una curva a partire da quello stesso centro.
- **GainMap** dopo la demosaicizzazione: una griglia di guadagni stesa sulla foto, una per colore.
  Rende uniforme la luce punto per punto ed elimina la dominante che alcuni obiettivi lasciano negli
  angoli (con i droni DJI gli angoli vengono alzati fino a 2,6 volte, il blu più del rosso).
  L'interruttore Vignettatura spegne anche questa.

Un DNG può chiedere degli opcode anche prima della demosaicizzazione, come fotositi difettosi da
riempire, le mappe di guadagno di un telefono per ogni fotosito colorato, tabelle e curve. Non sono
correzioni dell'obiettivo, e vengono sempre eseguiti alla lettura del file.

**La foto viene ricampionata una volta sola.** La correzione è l'ultimo passaggio della prima metà
della pipeline, subito dopo la demosaicizzazione. Ogni pixel del risultato viene letto dall'immagine
demosaicizzata nel punto in cui l'ha messo l'obiettivo, e lo stesso passaggio porta la foto alla
dimensione dello schermo. A dimensione piena la lettura è nitida (una curva di Catmull-Rom, limitata
ai quattro pixel più vicini in modo da non creare mai aloni). A dimensioni più piccole fa la media
di diversi punti distribuiti sul pixel. Una vista ingrandita sviluppa intorno a sé la parte di
sensore in più che serve alla correzione, quindi è identica a quella zona nella foto intera.

**Il contagocce del bilanciamento del bianco** legge la zona che indichi nella foto corretta,
ovunque l'abbia messa l'obiettivo.

Su una foto da 20 MP la correzione richiede circa 4,4 ms sulla scheda grafica e circa 0,2 s sul
processore.

## Il suo posto nella pipeline

Dopo la [demosaicizzazione](demosaic.md) e le frange viola, prima del [bilanciamento del
bianco](white-balance.md). Tutto quello che viene dopo, maschere comprese, lavora sulla foto
corretta. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```sh
bayerz analyze photo.orf            # "distortion: barrel, corners moved 247.0 px …"
                                    # "falloff:    corners raised 1.85 EV …"
bayerz edit photo.orf set lens.distortion=false
bayerz render photo.orf -o photo.jpg --set lens.enabled=false   # spente entrambe
```

Bayerz corregge i file RAW di Olympus e OM System (ORF), Panasonic (RW2), Sony (ARW, distorsione),
Canon (CR2, CR3), Nikon Z e Coolpix recenti (NEF, NRW, distorsione), Samsung (SRW, distorsione) e
Fujifilm (RAF), e i file DNG con gli opcode elencati sopra, compresi quelli dei droni DJI. Le altre fotocamere registrano le correzioni in modo diverso,
e arriveranno in seguito.
