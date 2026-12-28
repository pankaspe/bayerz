# La finestra

Le barre, le schede e i menu della camera oscura, e a che cosa serve ogni parte della finestra.

```console
bayerz darkroom photo.ORF other.ORF
```

La camera oscura è la finestra di Bayerz: la foto al centro, la barra laterale dei moduli a destra (o a
sinistra: [Impostazioni](settings.md#the-settings)), due barre basse in alto. Disegna tutto da sola, barra del
titolo compresa, in grigi neutri, così niente intorno alla foto influenza il tuo giudizio sui suoi colori.

![La camera oscura: un rifugio di metallo grigio in montagna che si specchia in un laghetto, prima e dopo uno accanto all'altro; a destra l'istogramma e la barra dei moduli con un livello di color grading aperto sulle sue tre ruote; sotto la foto gli strumenti e i dati, poi la striscia delle foto.](../../images/screens/darkroom.webp "La camera oscura: prima e dopo uno accanto all'altro, un livello Color grading aperto, la striscia delle foto in basso.")

## La barra del titolo

- **Il logo**, a sinistra: un clic fa scorrere fuori la versione e dove vengono sviluppate le foto (GPU o CPU);
  un altro clic le nasconde.
- **Il nome della foto**, al centro.
- **L'ingranaggio**: Apri foto…, Esporta… (la foto mostrata, vedi [Esportare una foto](export.md)), Impostazioni…,
  Comandi…, Scorciatoie da tastiera, Documentazione, Cerca aggiornamenti, Segnala un problema…, Informazioni su
  Bayerz, Esci.
- **I pulsanti della finestra**: riduci, ingrandisci, chiudi.

Trascina la parte vuota della barra per spostare la finestra, fai doppio clic per ingrandirla, clic destro per il
menu di sistema della finestra.

## Le schede

Sotto la barra del titolo c'è una scheda per foto, come in un editor di codice:

- `<` e `>` vanno indietro e avanti tra le schede che hai guardato (`Alt+←`, `Alt+→`).
- La **Libreria** è sempre la prima scheda, con i suoi quattro quadrati in arancione; non si chiude mai.
- Ogni foto ha la sua scheda, con il suo zoom e il suo punto nella barra laterale. Una scheda che si sta aprendo
  mostra un piccolo anello di puntini; una che non ce l'ha fatta dice perché.
- Anche le [Impostazioni](settings.md) (`Ctrl+,`) sono una scheda, con un ingranaggio; ce n'è una sola.
- `Ctrl+T` apre una scheda vuota, `Ctrl+W` ne chiude una, `Ctrl+Tab` e `Ctrl+Maiusc+Tab` passano dall'una
  all'altra, `Ctrl+1`…`Ctrl+9` saltano a una (1 la Libreria, 9 l'ultima).
- Una foto resta aperta finché non chiudi la sua scheda (`Ctrl+W` o la sua ×). `Esc` non fa mai uscire dalla
  camera oscura: lì annulla e basta (una forma che stai disegnando, un campo, un pannello). Per tornare alla
  Libreria lasciando aperta la foto, fai clic sulla scheda della Libreria o premi `Ctrl+1`.

## La striscia delle foto

Sotto la barra che sta sotto la foto, la **striscia delle foto** mostra in fila le foto della Libreria, come le
mostra la Libreria (filtrate, una serie come il suo scatto di copertina), con il contorno arancione su quella
mostrata. Un clic su un'altra la mostra **nella stessa scheda**, al posto di quella che c'era: le sue modifiche e la
cronologia sono già salvate nel suo file delle modifiche, quindi non si perde niente, e ritorna con lo stesso clic.
Una foto che ha già una sua scheda viene invece mostrata in quella. `←` e `→` fanno lo stesso con la foto prima o
dopo; mentre un controllo è attivo (dopo un clic su un cursore, o `↑` `↓`) muovono il suo valore, e `Esc` lo lascia.
La rotella scorre la striscia.

Le sue immagini si possono fare più alte o più basse, da 40 a 200 pixel: trascina il bordo superiore della striscia,
gira la rotella con `Ctrl` premuto sopra la striscia, o premi `Ctrl+↑` / `Ctrl+↓`. Un doppio clic sul bordo le riporta
a 54 pixel. Bayerz ricorda la dimensione.

`F`, o il pulsante della striscia a destra nella barra sotto la foto, la mostra o la nasconde; Bayerz ricorda la
scelta. `Tab` la nasconde insieme alle altre barre.

## Nascondere ciò che non è la foto

- `Tab` nasconde ogni barra e pannello e lascia sola la foto; un altro `Tab` li riporta.
- `Ctrl+B` nasconde solo la barra laterale. Trascina il suo bordo per allargarla o stringerla (da 240 a 560 pixel);
  un doppio clic sul bordo la riporta a 320.

## I comandi per nome

`Ctrl+K` (o l'ingranaggio, **Comandi…**) apre una ricerca su tutto quello che puoi fare nel punto in cui sei. Scrivi
qualche lettera di ciò che vuoi: `ritaglio`, `annulla`, `bianco`. `↑` `↓` scelgono, `Invio` esegue, `Esc` chiude senza
fare niente. Ogni comando mostra il suo tasto, così quelli che usi spesso ti insegnano la loro scorciatoia.

- Su una foto trova anche i moduli: uno di SVILUPPO viene portato in vista e aperto, una qualsiasi regolazione può
  essere aggiunta come **nuovo livello** su tutta la foto.
- Va anche alle schede della barra laterale, a una sezione delle impostazioni, a un altro tema, e a una scheda aperta
  con il nome della sua foto.
- Un comando che adesso non si può eseguire è attenuato e dice perché («Scegli prima una foto»).
- Maiuscole e accenti non contano. In italiano vengono trovati anche i nomi inglesi.

Mentre scrivi in un campo, o è aperta una finestra come Esporta, `Ctrl+K` aspetta.

## Le finestre sopra la finestra

Le scorciatoie da tastiera (`?`) e le informazioni su Bayerz si aprono sopra la finestra. `Esc` le chiude. Le
informazioni hanno un pulsante **Licenze** con la licenza di Bayerz (GNU AGPL 3.0 o successiva) e del suo carattere,
IBM Plex Sans (SIL Open Font License 1.1).

## Dopo un arresto anomalo

Se Bayerz si è fermato per un errore, l'avvio successivo lo dice in una riga sotto le schede, una volta sola. **Vedi il
rapporto** mostra che cosa ha annotato quando si è fermato; **Ignora** toglie la riga. Finché non la ignori, o non salvi,
copi o apri il suo rapporto, **Segnala un problema…** nel menu a ingranaggio mostra quell'arresto; dopo, la sessione in
corso. Non viene inviato niente se non lo invii tu: vedi [Segnalare un bug](../troubleshooting.md#reporting-a-bug).

## Aggiornamenti

Il menu a ingranaggio → **Cerca aggiornamenti** (o `Ctrl+K`) cerca una versione più nuova. Bayerz non cerca mai da solo.
Quando ce n'è una, la finestra elenca le novità rispetto alla tua; **Installa** la scarica, controlla che sia firmata con la
chiave di Bayerz, la prova, e solo allora passa a quella. Se un controllo non riesce non cambia niente, e la finestra dice
perché.

La versione installata parte al prossimo avvio di Bayerz. **Riavvia ora** la avvia subito e riapre le foto delle tue schede; se
ci sono ancora esportazioni da fare prima chiede, come quando esci. Puoi chiudere la finestra e continuare a lavorare mentre
scarica.

La versione precedente viene conservata: **Torna alla …**, in fondo alla finestra, ci torna, dal prossimo avvio. Una versione
più vecchia può non riuscire ad aprire le modifiche fatte con una più nuova.

Se nel frattempo un'altra versione è stata installata, da un terminale o da un'altra finestra, non cambia niente e la finestra
lo dice. Una versione ancora in funzione tiene la sua cartella finché non viene chiusa.

> [!NOTE]
> Una copia non installata con l'installatore viene avvisata di una nuova versione ma non cambiata: aggiornala nel modo in cui
> l'hai installata. L'elenco delle novità è in inglese.

**Documentazione**, nello stesso menu, apre questa wiki nel tuo browser, alle pagine della versione che usi. Se non è possibile
aprire un browser, il suo indirizzo va negli appunti.
