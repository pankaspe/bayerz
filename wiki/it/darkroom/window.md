# La finestra

Un giro della camera oscura: le barre, le schede, i menu e a cosa serve ogni parte della finestra.

```console
bayerz darkroom photo.ORF other.ORF
```

La foto sta al centro della finestra, con la barra dei moduli a destra (o a sinistra, se preferisci:
[Impostazioni](settings.md#the-settings)) e due barre basse in alto. Bayerz disegna da sé tutta la
finestra, compresa la barra del titolo, in grigi neutri, così che nulla intorno alla foto influenzi
la percezione dei colori.

![La camera oscura: un rifugio di metallo grigio in montagna che si specchia in un laghetto, prima e dopo uno accanto all'altro; a destra l'istogramma e la barra dei moduli con un livello di color grading aperto sulle sue tre ruote; sotto la foto gli strumenti e i dati, poi la striscia delle foto.](../../images/screens/darkroom.webp "La camera oscura: prima e dopo uno accanto all'altro, un livello Color grading aperto, la striscia delle foto in basso.")

## La barra del titolo

- **Il logo**, a sinistra. Con un clic vedi la versione e dove vengono sviluppate le foto (GPU o
  CPU), con un altro clic le nascondi.
- **Il nome della foto**, al centro.
- **L'ingranaggio**, con Apri foto…, Esporta… (per la foto mostrata, vedi [Esportare una
  foto](export.md)), Impostazioni…, Comandi…, Scorciatoie da tastiera, Documentazione, Cerca
  aggiornamenti, Segnala un problema…, Informazioni su Bayerz ed Esci.
- **I pulsanti della finestra**: riduci, ingrandisci, chiudi.

Trascina un punto vuoto della barra per spostare la finestra, fai doppio clic per ingrandirla e clic
destro per il menu di sistema.

## Le schede

Sotto la barra del titolo c'è una scheda per ogni foto, come in un editor di codice:

- `<` e `>` ti riportano avanti e indietro tra le schede che hai guardato (`Alt+←`, `Alt+→`).
- La **Libreria** è sempre la prima scheda, con i suoi quattro quadrati arancioni, e non si può
  chiudere.
- Ogni foto ha la sua scheda, che ricorda lo zoom e il punto in cui eri nella barra laterale. Mentre
  si apre mostra un piccolo anello di puntini; se non è riuscita ad aprire la foto, ti dice perché.
- Anche le [Impostazioni](settings.md) (`Ctrl+,`) si aprono in una scheda, con un ingranaggio. Ce
  n'è sempre una sola.
- `Ctrl+T` apre una scheda vuota e `Ctrl+W` ne chiude una. `Ctrl+Tab` e `Ctrl+Maiusc+Tab` passano da
  una scheda all'altra, `Ctrl+1`…`Ctrl+9` vanno dritti a una (1 è la Libreria, 9 l'ultima).
- Una foto resta aperta finché non chiudi la sua scheda (con `Ctrl+W` o con la ×). `Esc` non ti fa
  mai uscire dalla camera oscura: annulla solo quello che stai facendo, come una forma che stai
  disegnando, un campo o un pannello. Per tornare alla Libreria lasciando aperta la foto, fai clic
  sulla sua scheda o premi `Ctrl+1`.

## La striscia delle foto

In fondo alla finestra, la **striscia delle foto** mette in fila le foto della Libreria, così come
le mostra la Libreria (filtrate, e con ogni serie ridotta alla sua copertina). Quella su cui stai
lavorando ha il bordo arancione. Fai clic su un'altra per aprirla **nella stessa scheda**, al posto
di quella corrente. Non perdi nulla, perché modifiche e cronologia sono già salvate nel file delle
modifiche, e con un altro clic torni indietro. Se la foto che scegli ha già una scheda sua, passi a
quella.

`←` e `→` fanno lo stesso con la foto precedente e la successiva. Quando però un controllo è attivo,
dopo un clic su un cursore o dopo `↑` `↓`, ne cambiano il valore; per lasciarlo premi `Esc`. La
rotella fa scorrere la striscia.

Puoi rendere la striscia più alta o più bassa, da 40 a 200 pixel: trascina il suo bordo superiore,
gira la rotella tenendo premuto `Ctrl`, oppure premi `Ctrl+↑` / `Ctrl+↓`. Con un doppio clic sul
bordo torna a 54 pixel. Per mostrarla o nasconderla premi `F` o usa il pulsante a destra nella barra
sotto la foto. Bayerz ricorda entrambe le scelte. `Tab` nasconde la striscia insieme alle altre
barre.

## Nascondere tutto tranne la foto

- `Tab` nasconde tutte le barre e i pannelli e lascia solo la foto. Premilo di nuovo per farli
  tornare.
- `Ctrl+B` nasconde solo la barra laterale. Per allargarla o stringerla (da 240 a 560 pixel)
  trascina il suo bordo; con un doppio clic torna a 320.

## Cercare un comando per nome

Se non ricordi dove si trova qualcosa, premi `Ctrl+K` (o scegli **Comandi…** nel menu a ingranaggio)
e scrivi qualche lettera di quello che cerchi, come `ritaglio`, `annulla` o `bianco`. Con `↑` `↓`
scorri i risultati, con `Invio` esegui quello scelto, con `Esc` chiudi l'elenco. Accanto a ogni
comando c'è la sua scorciatoia, così a poco a poco impari quelle che usi di più.

- Quando è aperta una foto trovi anche i moduli. Un modulo di SVILUPPO viene portato in vista e
  aperto, mentre una regolazione viene aggiunta come **nuovo livello** su tutta la foto.
- Puoi anche passare a una scheda della barra laterale, a una sezione delle impostazioni, a un altro
  tema o a una scheda aperta, cercandola con il nome della foto.
- I comandi che in quel momento non si possono usare sono attenuati e spiegano il motivo («Scegli
  prima una foto»).
- Maiuscole e accenti non contano. In italiano puoi cercare anche con i nomi inglesi.

`Ctrl+K` non funziona mentre scrivi in un campo o mentre è aperta una finestra come Esporta.

## Scorciatoie e informazioni

Le scorciatoie da tastiera (`?`) e le informazioni su Bayerz si aprono sopra la finestra e si
chiudono con `Esc`. Nelle informazioni, il pulsante **Licenze** mostra la licenza di Bayerz (GNU
AGPL 3.0 o successiva) e quella del suo carattere, IBM Plex Sans (SIL Open Font License 1.1).

## Dopo un arresto anomalo

Se Bayerz si è fermato per un errore, all'avvio successivo te lo dice in una riga sotto le schede,
una volta sola. **Vedi il rapporto** mostra cosa ha registrato quando si è fermato, **Ignora**
toglie la riga. Finché non la ignori, o non salvi, copi o apri il rapporto, **Segnala un problema…**
nel menu a ingranaggio si riferisce a quell'arresto; dopo, alla sessione in corso. Non viene inviato
nulla, a meno che non sia tu a farlo: vedi [Segnalare un
bug](../troubleshooting.md#reporting-a-bug).

## Aggiornamenti

**Cerca aggiornamenti**, nel menu a ingranaggio (o con `Ctrl+K`), controlla se c'è una versione più
nuova. Bayerz non lo fa mai di sua iniziativa. Se la trova, ti mostra le novità rispetto alla tua.
**Installa** la scarica, controlla che sia firmata con la chiave di Bayerz e la prova prima di
metterla al posto della tua. Se uno di questi controlli non riesce non cambia nulla, e ti viene
detto perché.

Durante il download puoi chiudere la finestra e continuare a lavorare. La nuova versione parte al
prossimo avvio di Bayerz, oppure subito con **Riavvia ora**, che riapre anche le foto delle tue
schede. Se ci sono ancora esportazioni da completare prima ti chiede conferma, come quando esci.

La versione precedente viene conservata: con **Torna alla …**, in fondo alla finestra, la ritrovi al
prossimo avvio. Tieni presente che una versione più vecchia potrebbe non riuscire ad aprire le
modifiche fatte con una più nuova.

Se nel frattempo è stata installata un'altra versione, da un terminale o da un'altra finestra, non
cambia nulla e ti viene segnalato. Una versione ancora in uso conserva la sua cartella finché non la
chiudi.

> [!NOTE]
> Se non hai usato l'installatore, Bayerz ti avvisa delle nuove versioni ma non tocca la tua copia:
> aggiornala nello stesso modo in cui l'hai installata. L'elenco delle novità è in inglese.

**Documentazione**, nello stesso menu, apre questa wiki nel browser, alle pagine della versione che
stai usando. Se non è possibile aprire un browser, l'indirizzo viene copiato negli appunti.
