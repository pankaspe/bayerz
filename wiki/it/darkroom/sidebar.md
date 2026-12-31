# La barra dei moduli

Il grafico in cima, i moduli e i loro controlli, come vengono salvate le modifiche e cosa dice il
file della foto.

In cima alla barra laterale c'è un grafico, calcolato sulla foto sviluppata così come la vedi sullo
schermo. Con le quattro icone nell'angolo in alto a destra scegli quale (ognuna ha un suggerimento,
e quella in uso è nel colore d'accento). Bayerz ricorda la scelta.

- **Istogramma**: quanti pixel ci sono a ogni livello di rosso, verde e blu, con quelli scuri a
  sinistra.
- **Forma d'onda**: la luminosità della foto (luma), dal lato sinistro al destro. Il nero è in basso
  e il bianco in alto, con linee a 0, 25, 50, 75 e 100 %.
- **Parata RGB**: la stessa cosa per rosso, verde e blu, uno accanto all'altro.
- **Vettorscopio**: i colori disposti in cerchio, con il grigio al centro e quelli più intensi verso
  l'esterno. I quadratini segnano rosso, giallo, verde, ciano, blu e magenta al 75 %, e una linea
  che parte dal centro mostra dove cadono i toni della pelle.

L'istogramma conta tutti i pixel dell'anteprima. Gli altri tre ne contano uno su quattro, che basta
per il dettaglio che mostrano.

Sotto il grafico vedi com'è stata scattata la foto, secondo il file: focale, diaframma, tempo e ISO,
poi fotocamera e obiettivo. Queste informazioni restano visibili in tutte le schede; il resto lo
trovi in [Info](#info).

Più in basso ci sono quattro schede: **Moduli**, **Maschere** (le maschere delle tue modifiche, a
partire da quelle con un nome: vedi [Maschere](../editing/masks.md#the-masks-tab)), **Cronologia**
(vedi [Cronologia e istantanee](../editing/history.md)) e **Info**.

## Info

Qui trovi quello che il file dice della foto, diviso in quattro gruppi:

- **Fotocamera**: la fotocamera e il suo numero di serie, l'obiettivo e il suo numero di serie, il
  firmware.
- **Scatto**: quando è stata scattata (con il fuso orario impostato nella fotocamera), la **Modalità**
  della fotocamera (High Res, Live ND, HDR…), con lo stesso segno viola della scheda, la **Serie** a
  cui appartiene (un bracketing o una raffica, e quale scatto è), i **Megapixel**, tempo, diaframma,
  ISO, compensazione dell'esposizione, focale (con l'equivalente nel 35 mm, se il file lo indica),
  programma, misurazione, flash e bilanciamento del bianco.
- **Colore**: lo spazio in cui la fotocamera crea il suo JPEG (sRGB o Adobe RGB, secondo le sue
  impostazioni; il RAW non ne ha uno), lo spazio di lavoro (Rec. 2020 lineare, più ampio di Adobe
  RGB), quello dello schermo (sRGB) e il profilo di esportazione (Impostazioni).
- **File**: il nome, la cartella e le dimensioni della foto in pixel.

Se il file non contiene un'informazione, la sua riga non compare. A leggere il file è il
decodificatore isolato, come per `bayerz info` (vedi [info](../command-line/info.md)).

## I moduli: una pila di livelli

Nella scheda **Moduli** i moduli sono impilati come livelli, e **quello in alto è applicato per
ultimo**. L'ordine è quello della pipeline e non cambia mai.

- **SVILUPPO**, in basso, contiene quello che serve a ogni foto. I suoi moduli lavorano su tutta la
  foto e non accettano maschere, come ricorda il lucchetto accanto al titolo. Dall'alto in basso:
  AgX (che forma l'immagine), Esposizione, Nitidezza di acquisizione, Bilanciamento del bianco,
  Ritaglio, Obiettivo, Ritocco, Riduzione rumore raw, Sensore. Con un clic sul titolo chiudi la
  sezione.
- **REGOLAZIONI**, sopra, contiene quello che aggiungi alla foto, ogni livello con la sua maschera.
  Scorre per conto suo, e quando è vuota te lo dice.
- **+ Aggiungi una regolazione con maschera**, sempre in fondo, crea un nuovo livello. Prima scegli
  il modulo (Esposizione, Bilanciamento del bianco, Filtro graduato, Vignetta, Contrasto locale,
  Equalizzatore colore, Bianco e nero, Color grading, Nitidezza), poi da dove far partire la
  maschera: **Tutta la foto**, oppure Ombre, Toni medi, Alte luci, Cielo (vedi
  [Maschere](../editing/masks.md)). Il livello si apre, pronto da usare.

Ogni modulo occupa una riga, con:

- una **striscia** a sinistra e un'**icona**, entrambe nel colore della sua categoria: Raw (viola),
  Base (blu), Dettaglio (verde), Colore (rosa), Effetti (verde acqua);
- il **nome**. Una regolazione mostra prima il suo (Cielo, Livello…), poi quello del modulo, più
  tenue;
- l'**impostazione attuale**, a destra: +0,37 EV, Come scattata, Auto, Medio, Ricostruisci, Spento;
- per le regolazioni, la **miniatura della maschera**, in cui è bianca la parte su cui agisce. Per
  un momento, dopo che hai cambiato la maschera, al suo posto vedi un disco sfumato. Con un clic
  apri il livello e il suo **pannello della maschera**, accanto alla barra laterale, pronto per
  **M**; con un altro clic chiudi il pannello;
- l'**occhio**, che spegne il modulo. La riga si attenua e l'impostazione diventa Spento. AgX e il
  Bilanciamento del bianco e l'Esposizione della foto non si possono spegnere, quindi hanno un
  occhio tenue, con un suggerimento che spiega perché. La Nitidezza di acquisizione è attiva finché
  non la spegni, la Riduzione rumore raw è spenta finché non scegli un preset.

### I tuoi preset

Quando un modulo è aperto, nella sua riga c'è un **pulsante con un elenco**, accanto a ↺. Nel suo
menu trovi:

- **Valori predefiniti**, per tornare ai valori iniziali del modulo;
- **i preset che hai salvato** per questo modulo, con un segno di spunta accanto a quello in uso;
- **Salva questi valori…**, per conservare i valori attuali con un nome di 32 caratteri al massimo.
  Se usi il nome di un preset che esiste già, lo sostituisci;
- **Rinomina o elimina…**, che li elenca tutti.

Un preset contiene i valori ma non la maschera, quindi puoi salvarlo da una regolazione sul cielo e
usarlo su un viso. Applicarlo conta come una sola modifica, che annulli con `Ctrl+Z`. Le foto
conservano i valori che hanno ricevuto: se elimini un preset, nessuna cambia. Quando la riga è
chiusa, mostra il nome del preset.

Ritaglio, Ritocco e Sensore non hanno preset. Per ogni altro modulo puoi salvarne fino a 20. Sono in
`module-presets.zon`, nella cartella di Bayerz (`~/.config/bayerz`): per usarli su un altro
computer, copia quel file. Se invece vuoi passare ad altre foto tutte le modifiche di una, maschere
comprese, vedi [Preset](../editing/presets.md).

### Sensore

Le correzioni che riguardano il sensore e l'obiettivo sono raccolte in una sola riga, **Sensore**,
in fondo a SVILUPPO. Nella pipeline vengono per prime, e avrai raramente bisogno di toccarle. La
riga mostra come sono impostati alte luci e falsi colori (Ricostruisci · Basso) e non ha un occhio.
Quando la apri, ogni correzione ha la sua linea, con una breve spiegazione sotto il nome e il
controllo a destra:

- **Pixel caldi** (puntini luminosi fissi): un interruttore. Vedi [Pixel
  caldi](../modules/hot-pixels.md).
- **Alte luci** (le zone bruciate): Ricostruisci, Taglia o Spento. Vedi [Alte
  luci](../modules/highlights.md).
- **Aberrazione cromatica** (bordi colorati verso gli angoli): un interruttore. Vedi [Aberrazione
  cromatica](../modules/chromatic-aberration.md).
- **Frange viola** (contorni viola sui bordi scuri): Spento, Basso o Alto. Vedi [Aberrazione
  cromatica](../modules/chromatic-aberration.md).
- **Falsi colori** (puntini sui dettagli fini): Spento, Basso o Alto. Vedi
  [Demosaicizzazione](../modules/demosaic.md).
- **Demosaicizzazione** (il metodo che completa i colori): RCD, o X-Trans sui sensori X-Trans di
  Fujifilm. È solo un'indicazione, non si può cambiare.

La soglia dei pixel caldi è sotto **Avanzate**. **↺** riporta tutto ai valori predefiniti. Ogni
correzione resta comunque un modulo a sé, ed è così che la chiamano la cronologia, il file delle
modifiche e la riga di comando: `hot_pixels`, `highlights`, `chromatic_aberration` e `demosaic`.

### Obiettivo

La riga **Obiettivo**, sopra Riduzione rumore raw, corregge la distorsione e gli angoli scuri con i
dati che la fotocamera ha registrato sull'obiettivo. Ha due interruttori, **Distorsione** e
**Vignettatura**, e una linea che dice cosa contiene il file; l'occhio spegne entrambe. Vedi
[Obiettivo](../modules/lens.md).

### Ritocco

La riga **Ritocco**, sotto Obiettivo, copre le piccole imperfezioni (polvere sul sensore, un
rametto, una scia nel cielo) con una parte dell'immagine lì vicino. Quando la apri trovi **Ritocca
sulla foto** (o **Q**), una breve spiegazione e una riga per ogni punto (**Punto 1 · Cerchio ·
Correggi**): con un clic lo scegli, con la × lo elimini. Sotto ci sono il riempimento, la sfumatura
e l'opacità del punto scelto. Da chiusa, la riga dice quanti punti ci sono, e il suo occhio mostra
la foto senza. Vedi [Ritocco](../modules/retouch.md).

### Ritaglio

La riga **Ritaglio**, tra Bilanciamento del bianco e Obiettivo, mostra in pixel le dimensioni che
stai tenendo. Contiene il menu **Formato**, **Inverti**, il cursore **Angolo** e due pulsanti che avviano
gli strumenti sulla foto, **Ritaglia sulla foto** (C) e **Raddrizza** (R). Da chiusa indica la forma
e l'angolo. Il suo occhio fa tornare la foto intera senza dimenticare il ritaglio. Vedi
[Ritaglio](../modules/crop.md).

### Nomi e gruppi

Per rinominare una regolazione premi **F2**, o scegli **Rinomina** nel menu che si apre con il clic
destro, e scrivi direttamente nella riga: `Invio` conferma, `Esc` rinuncia. Se riscrivi il nome
originale, il tuo viene tolto. Il nuovo nome serve solo a te: la cronologia e la riga di comando
continuano a usare quello originale (`exposure:sky`), e il cambio conta come una sola modifica nella
cronologia.

Per raccogliere tutte le regolazioni di un modulo sotto un'unica riga, come **Esposizione ×3**,
premi **Ctrl+G** o scegli **Raggruppa i livelli Esposizione** nel menu. Con un clic sulla riga la
apri, con il suo occhio nascondi o mostri tutti i livelli in un colpo solo. **Separa**, o un altro
Ctrl+G, scioglie il gruppo. Il gruppo viene salvato con la variante, e si apre da solo quando scegli
o aggiungi uno dei suoi livelli.

**Mostra**, in alto, elenca tutte le categorie o una sola. Il pulsante con l'etichetta, lì accanto,
scrive la categoria dopo il nome di ogni modulo.

### Un modulo alla volta

Quando fai clic su una riga questa si apre, e quella che era aperta si chiude. Così la pila resta
corta e hai sempre davanti il modulo su cui stai lavorando. La riga aperta è illuminata, e una barra
nel **colore della sua categoria** la affianca insieme ai suoi controlli. Nella riga compaiono anche
**↺**, che torna ai valori predefiniti (per l'esposizione è quello della fotocamera, +0,37 EV sulla
OM-1) e, se è una regolazione, la **×** per eliminarla. Le altre righe passano a un grigio più
spento. Quella aperta si riconosce comunque anche senza il colore, dalla freccetta e dai controlli.
Mentre è aperto un modulo di SVILUPPO, la sezione prende lo spazio che le serve e alle regolazioni
restano tre righe. Ogni modulo aperto comincia con una breve frase che dice cosa fa.

Le righe si aprono e si chiudono scorrendo, così puoi seguire dove vanno i controlli. Se preferisci
evitare il movimento, scegli **Animazioni: Ridotte** nelle [Impostazioni](settings.md).

Con **Maiusc+clic** su una seconda riga le tieni aperte entrambe, per esempio per confrontare due
esposizioni. Un clic normale su un'altra riga torna ad aprirne una sola. Se preferisci aprire e
chiudere ogni riga per conto suo, scegli **Moduli aperti: più di uno** nelle
[Impostazioni](settings.md).

I parametri meno usati sono raccolti sotto **Avanzate**, in un cassetto un po' più scuro all'interno
del modulo. Se i parametri di un modulo sono divisi in gruppi (AgX ha Gamma d'ingresso, Curva e
Stile), ogni gruppo ha il suo titolo e le sue Avanzate. Cosa fa ogni modulo è spiegato in
[Moduli](../modules/overview.md).

## AgX

Sotto la gamma, **Gamma automatica** imposta il bianco e il nero in base alla luce della foto (vedi
[AgX](../modules/agx.md)); ognuno dei due è una modifica nella cronologia. La riga **Ricostruzione
delle alte luci: METODO →** (o **spenta**) apre Sensore.

## Cambiare un valore

- **Trascina** un cursore e la foto cambia mentre ti muovi. La modifica viene salvata quando lo
  lasci.
- **Fai doppio clic** su un cursore per riportare solo quel valore al predefinito.
- **Scrivi** un numero: premi `Invio` sul cursore attivo, scrivilo e premi di nuovo `Invio`.
- **Gira la rotella**, o usa due dita sul touchpad, sopra il pomello di un cursore. Non serve un
  clic: il pomello si illumina e il valore si muove a piccoli passi, o più grandi con `Maiusc`.
  L'intero gesto conta come una sola modifica. Se cominci a scorrere in un altro punto si muove la
  barra laterale, e continua a farlo finché non ti fermi, anche se un pomello passa sotto il
  puntatore. Sul touchpad gli elenchi continuano a scorrere quando sollevi le dita e si fermano
  quando le riappoggi; sopra un pomello, muovere le dita verso l'alto aumenta sempre il valore.
  Tenendo premuto `Ctrl`, la rotella muove qualsiasi cursore sotto il puntatore.
- **Usa la tastiera**: `↑` `↓` passano da un controllo all'altro, `←` `→` cambiano il valore, `Tab`
  va al campo successivo mentre scrivi, `Esc` esce.

Ogni modifica è una voce della cronologia e viene scritta nel file delle modifiche appena la fai.
Non c'è un pulsante Salva, e quando chiudi la finestra non perdi nulla.

## Bilanciamento del bianco

L'elenco **Luce** contiene i preset: Come scattata, Auto, Luce diurna, Nuvoloso, Ombra, Tungsteno,
Fluorescente, Flash e Personalizzato. Quando ne scegli uno, Temperatura e Tinta mostrano i suoi
valori. Se poi muovi uno dei due cursori, la luce diventa Personalizzata, a partire da lì.

Con **Preleva una zona neutra** fai clic, o trascini, su qualcosa che nella foto dovrebbe essere
grigio, e Bayerz regola la luce perché lo sia. Con `Esc` rinunci.

## Quando il file delle modifiche non si può leggere

Se il file delle modifiche di una foto è danneggiato, o è stato scritto da una versione più nuova di
Bayerz, la foto si apre con le modifiche bloccate. Puoi guardarla ma non cambiarla, e quel file non
viene mai sovrascritto.
