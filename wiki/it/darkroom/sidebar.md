# La barra dei moduli

Il grafico, i moduli e i loro controlli, come si fa e si salva una modifica, e le informazioni sulla foto.

In cima alla barra laterale c'è un grafico della foto sviluppata, come la mostra lo schermo. Quattro icone nell'angolo in alto a
destra scelgono quale (ognuna ha un suggerimento; quella in uso è nel colore d'accento), e la scelta resta per la volta dopo:

- **Istogramma**: quanti pixel ci sono a ogni livello di rosso, verde e blu, con lo scuro a sinistra.
- **Forma d'onda**: la luminosità della foto (luma) da sinistra a destra, com'è attraverso la foto, con il nero in basso e il bianco in
  alto; linee a 0, 25, 50, 75 e 100 %.
- **Parata RGB**: lo stesso per rosso, verde e blu, uno accanto all'altro.
- **Vettorscopio**: i colori intorno a un cerchio, il grigio al centro, tanto più intensi quanto più sono lontani; dei quadratini segnano
  rosso, giallo, verde, ciano, blu e magenta al 75 %, e una linea che parte dal centro indica dove cadono i toni della pelle.

L'istogramma conta ogni pixel dell'anteprima; gli altri uno su quattro, abbastanza per il loro dettaglio.

Sotto il grafico c'è come è stata scattata la foto, secondo il file: focale, diaframma, tempo e ISO, poi fotocamera e obiettivo. Resta lì in
ogni scheda; il resto di ciò che dice il file è in [Info](#info).

Poi quattro schede: **Moduli**, **Maschere** (le maschere delle modifiche, prima quelle con un nome: vedi
[Maschere](../editing/masks.md#the-masks-tab)), **Cronologia** (vedi [Cronologia e istantanee](../editing/history.md)) e **Info**.

## Info

Quello che il file dice della foto, una riga per voce, in quattro gruppi:

- **Fotocamera**: la fotocamera, il suo numero di serie, l'obiettivo, il suo numero di serie, il firmware.
- **Scatto**: quando è stata scattata (con il fuso orario impostato nella fotocamera), il **Modo** della fotocamera (High Res, Live ND,
  HDR…), con il segno viola della sua scheda, la **Serie** a cui la foto appartiene (un bracketing o una raffica, e quale scatto è), i suoi
  **Megapixel**, tempo, diaframma, ISO, compensazione dell'esposizione, focale (e l'equivalente nel 35 mm quando il file lo dà),
  programma, misurazione, flash e bilanciamento del bianco.
- **Colore**: lo spazio in cui la fotocamera fa il suo JPEG (sRGB o Adobe RGB, come impostato nella fotocamera; il RAW di per sé non ne ha
  uno), lo spazio di lavoro (Rec. 2020 lineare, più ampio di Adobe RGB), quello dello schermo (sRGB) e il profilo di esportazione
  (Impostazioni).
- **File**: il suo nome, la sua cartella e le dimensioni della foto in pixel.

Una riga su cui il file non dice niente viene omessa. Il file viene letto dal decodificatore isolato, come per `bayerz info` (vedi
[info](../command-line/info.md)).

## I moduli: una pila di livelli

Sotto **Moduli** i moduli sono una sola pila, come i livelli: **quello in alto è applicato per ultimo**. L'ordine è quello della pipeline e
non cambia mai.

- **SVILUPPO**, ancorato in basso: ciò che serve a ogni foto, su tutta la foto e mai con una maschera. Dall'alto in basso: AgX (che forma
  l'immagine), Esposizione, Nitidezza di acquisizione, Bilanciamento del bianco, Ritaglio, Obiettivo, Ritocco, Riduzione rumore raw,
  Sensore. Un clic sul titolo lo chiude. Un lucchetto accanto al titolo dice che questi non accettano maschere.
- **REGOLAZIONI**, sopra, in uno spazio loro che scorre: ciò che aggiungi alla foto, ognuna attraverso la sua maschera. Quando è vuoto, lo
  dice.
- **+ Aggiungi una regolazione con maschera**, fissato in fondo: scegli il modulo (Esposizione, Bilanciamento del bianco, Filtro graduato,
  Vignetta, Contrasto locale, Equalizzatore colore, Bianco e nero, Color grading, Nitidezza), poi da dove parte la sua maschera: per prima
  **Tutta la foto**, oppure Ombre, Toni medi, Alte luci, Cielo (vedi [Maschere](../editing/masks.md)). Il nuovo livello si apre, pronto.

Ogni modulo è una riga:

- una **striscia** a sinistra e un'**icona** nel colore della sua categoria: Raw (viola), Base (blu), Dettaglio (verde), Colore (rosa),
  Effetti (verde acqua);
- il suo **nome**; una regolazione mostra il proprio nome (Cielo, Livello…), poi il suo modulo, più tenue;
- a destra, **come è impostato**: +0,37 EV, Come scattata, Auto, Medio, Ricostruisci, Spento;
- la **miniatura della maschera** di una regolazione: la sua maschera vera, piccola e dritta (bianco: tutta la foto; un disco sfumato mentre
  viene letta, un momento dopo che la maschera è cambiata). Un clic apre il livello e il suo **pannello della maschera** accanto alla barra
  laterale, pronto per **M** (un altro clic chiude il pannello);
- il suo **occhio**: chiuso, il modulo è spento, la sua riga si attenua e il suo valore dice Spento. I moduli che non si possono spegnere (AgX, il
  Bilanciamento del bianco e l'Esposizione della foto) mostrano un occhio tenue che non fa niente; il suo suggerimento dice perché. La
  Nitidezza di acquisizione è attiva finché non la chiudi; la Riduzione rumore raw è spenta finché non scegli un preset.

### I tuoi preset

Un modulo aperto ha nella sua riga un **pulsante con un elenco**, accanto a ↺. Il suo menu contiene:

- **Valori predefiniti**: di nuovo i valori del modulo;
- **i preset che hai salvato** per questo modulo, con un segno di spunta accanto a quello in uso;
- **Salva questi valori…**: i valori del modulo conservati con un nome, fino a 32 caratteri. Se usi il nome di un preset che hai già, lo
  sostituisce;
- **Rinomina o elimina…**: il loro elenco.

Un preset contiene i valori e non la maschera, quindi uno salvato da una regolazione sul cielo può andare a un'altra su un viso. Applicarlo è una
sola modifica: `Ctrl+Z` lo toglie. Le foto tengono i valori che hanno ricevuto: eliminare un preset non ne cambia nessuna. La riga chiusa dice
il nome del preset.

Ritaglio, Ritocco e Sensore non ne hanno. Al massimo 20 per ogni modulo, in `module-presets.zon` nella cartella di Bayerz (`~/.config/bayerz`):
copia il file per portarli su un altro computer. Per dare ad altre foto tutte le modifiche di una, maschere comprese, vedi
[Preset](../editing/presets.md).

### Sensore

Le correzioni di ciò che hanno registrato il sensore e l'obiettivo stanno in una sola riga, **Sensore**, in fondo a SVILUPPO: nella pipeline
vengono per prime e si toccano di rado. Il suo valore dice come sono impostati alte luci e falsi colori (Ricostruisci · Basso). Non ha un
occhio: aperta, ogni parte ha la sua linea, con il nome sopra una breve spiegazione e il controllo a destra:

- **Pixel caldi** (puntini luminosi fissi): un interruttore. Vedi [Pixel caldi](../modules/hot-pixels.md).
- **Alte luci** (la luce bruciata): Ricostruisci, Taglia o Spento. Vedi [Alte luci](../modules/highlights.md).
- **Aberrazione cromatica** (bordi colorati verso gli angoli): un interruttore. Vedi
  [Aberrazione cromatica](../modules/chromatic-aberration.md).
- **Frange viola** (contorni viola sui bordi scuri): Spento, Basso o Alto. Vedi
  [Aberrazione cromatica](../modules/chromatic-aberration.md).
- **Falsi colori** (puntini sui dettagli fini): Spento, Basso o Alto. Vedi [Demosaicizzazione](../modules/demosaic.md).
- **Demosaicizzazione** (come viene completato il colore): RCD, o X-Trans sui sensori X-Trans di Fujifilm; solo mostrata.

**Avanzate** contiene la soglia dei pixel caldi. **↺** riporta tutto ai valori predefiniti. Ogni parte resta un modulo a sé: la cronologia, il file
delle modifiche e la riga di comando le chiamano `hot_pixels`, `highlights`, `chromatic_aberration` e `demosaic`.

### Obiettivo

La riga **Obiettivo**, sopra Riduzione rumore raw, annulla la distorsione e gli angoli più scuri che la fotocamera ha registrato per il suo
obiettivo. Aperta, ha due interruttori, **Distorsione** e **Vignettatura**, e una linea che dice che cosa registra il file; il suo occhio spegne
entrambe. Vedi [Obiettivo](../modules/lens.md).

### Ritocco

La riga **Ritocco**, sotto Obiettivo, copre piccole cose (polvere sul sensore, un rametto, una scia nel cielo) con l'immagine lì vicino. Aperta, ha
**Ritocca sulla foto** (o **Q**), come funziona, e i punti, uno per riga (**Punto 1 · Cerchio · Correggi**: un clic lo sceglie, la sua × lo toglie),
con il riempimento, la sfumatura e l'opacità di quello scelto. Il suo valore dice quanti punti ci sono; il suo occhio mostra la foto senza. Vedi
[Ritocco](../modules/retouch.md).

### Ritaglio

La riga **Ritaglio**, tra Bilanciamento del bianco e Obiettivo, dice le dimensioni tenute in pixel e contiene il menu **Forma**, **Gira**, il cursore
**Angolo** e due pulsanti: **Ritaglia sulla foto** (C) e **Raddrizza** (R), che prendono gli strumenti sulla foto. Il suo valore dice la forma e
l'angolo; il suo occhio mostra di nuovo tutta la foto senza dimenticare il ritaglio. Vedi [Ritaglio](../modules/crop.md).

### Nomi e gruppi

**F2**, o **Rinomina** nel menu del clic destro di un livello, modifica il nome di una regolazione lì dov'è: `Invio` lo conferma, `Esc` lo lascia.
Riscrivere il suo nome originale toglie quello nuovo. Il nome si vede e basta: la cronologia e la riga di comando continuano a chiamare il livello
con il suo (`exposure:sky`), e il cambio di nome è una sola voce della cronologia.

**Ctrl+G**, o **Raggruppa i livelli Esposizione** nel menu, raccoglie tutte le regolazioni di quel modulo sotto una riga, **Esposizione ×3**, chiusa.
Un clic la apre; il suo occhio le nasconde o le mostra tutte, come una sola modifica. **Separa** nel suo menu, o un altro Ctrl+G, le lascia andare. Un
gruppo resta con la variante; si apre da solo quando uno dei suoi livelli viene scelto o aggiunto.

**Mostra**, in alto, elenca tutte le categorie o una sola. Il pulsante con l'etichetta accanto scrive la categoria di ogni modulo dopo il suo nome.

### Un modulo alla volta

Un clic su una riga la apre, e chiude quella che era aperta, così la pila resta corta e il modulo su cui lavori è quello che vedi. La riga aperta è
illuminata, una barra nel **colore della sua categoria** scende lungo la riga e i suoi controlli, e nella riga compaiono **↺** (torna ai valori
predefiniti; per l'esposizione è quello della fotocamera, +0,37 EV sulla OM-1) e, per una regolazione, la sua **×** (la toglie). Ogni altra riga passa
a un grigio più spento, così quella aperta risalta; ha anche la freccetta aperta e i suoi controlli, quindi non è mai indicata solo dal colore. Mentre
è aperto un modulo di SVILUPPO, SVILUPPO prende lo spazio che gli serve e le regolazioni tengono tre righe. Un modulo aperto comincia con una frase breve
su ciò che fa.

Le righe si aprono e si chiudono scorrendo, in un attimo, così vedi dove vanno i controlli; con **Animazioni: Ridotte** nelle [Impostazioni](settings.md)
lo fanno di colpo.

**Maiusc+clic** su una seconda riga la apre accanto alla prima: per confrontare due esposizioni, per esempio. Un clic normale su un'altra riga torna a
una sola. Nelle Impostazioni, **Moduli aperti: quanti vuoi** lascia che ogni riga si apra e si chiuda per conto suo (vedi [Impostazioni](settings.md)).

I parametri segnati come avanzati sono raccolti sotto un titolo **Avanzate**; aperti, stanno in un cassetto un po' più scuro, incassato nel modulo. Un
modulo i cui parametri sono divisi in gruppi (AgX: Gamma d'ingresso, Curva, Stile) mostra un titolo sopra ognuno, e ogni gruppo ha le sue Avanzate. Che
cosa fa ogni modulo è in [Moduli](../modules/overview.md).

## AgX

Sotto la gamma, **Gamma automatica** imposta il bianco e il nero a partire dalla luce della foto (vedi [AgX](../modules/agx.md)); una modifica nella
cronologia per ognuno. La riga **Ricostruzione delle alte luci: METODO →** (o **spento**) apre Sensore.

## Cambiare un valore

- **Trascina** un cursore. La foto segue mentre ti muovi; la modifica viene salvata quando lasci.
- **Doppio clic** su un cursore per riportare solo quel valore al suo predefinito.
- **Scrivi** un numero: premi `Invio` su un cursore attivo, scrivi, di nuovo `Invio`.
- **La rotella** o il touchpad: se cominci sopra il pomello di un cursore (senza clic), muove il valore a piccoli passi, con `Maiusc` a passi grandi; il
  pomello si illumina mentre tiene la rotella, e un gesto è una sola modifica. Uno scorrimento cominciato altrove fa scorrere la barra laterale, anche quando
  un pomello passa sotto il puntatore, finché non ti fermi. Su un touchpad un elenco prosegue quando sollevi le dita, e si ferma quando le riappoggi; sopra
  un pomello, dita verso l'alto vuol dire sempre di più. Con `Ctrl` premuto, la rotella muove qualunque cursore sotto il puntatore.
- **La tastiera**: `↑` `↓` passano da un controllo all'altro, `←` `→` cambiano il valore, `Tab` va al campo successivo mentre scrivi, `Esc` esce.

Ogni modifica è una voce della cronologia, salvata nel file delle modifiche della foto appena la fai. Non c'è un pulsante Salva, e non c'è niente da perdere
quando la finestra si chiude.

## Bilanciamento del bianco

L'elenco **Luce** contiene i preset: Come scattata, Auto, Luce diurna, Nuvoloso, Ombra, Tungsteno, Fluorescente, Flash, Personalizzato. Mentre è scelto un
preset, Temperatura e Tinta mostrano la luce di quel preset; muovere una delle due rende la luce Personalizzata, partendo da lì.

**Preleva una zona neutra**: fai clic, o trascina, su qualcosa nella foto che dovrebbe essere grigio; la luce viene impostata in modo che lo sia. `Esc`
rinuncia.

## Quando il file delle modifiche non si può leggere

Se il file delle modifiche di una foto è rovinato, o è stato scritto da un Bayerz più nuovo, la foto si apre con le modifiche bloccate: puoi guardare, ma non
viene cambiato niente, e quel file non viene mai sovrascritto.
