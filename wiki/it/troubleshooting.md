# Risolvere i problemi

Cosa fare quando qualcosa non funziona, e come segnalare un bug.

## La foto viene sviluppata sul processore, non sulla scheda grafica

Puoi vedere dove è stata sviluppata una foto alla fine della riga scritta da `render` e, nella
camera oscura, dal logo nella barra del titolo. La camera oscura mostra anche un piccolo processore
nella barra sotto le foto sviluppate lì. Ferma il puntatore sopra per leggere il motivo, o fai clic
per andare all'impostazione. Se hai una scheda grafica:

- Controlla che **Scheda grafica** nelle [impostazioni](darkroom/settings.md) non sia su Spento.
- Controlla che sia installato un driver Vulkan. `vulkaninfo --summary` dovrebbe elencare la tua
  scheda (con RADV di Mesa per AMD, ANV per Intel, o il driver proprietario per NVIDIA).
- Prova `bayerz render photo.ORF -o test.jpg --backend gpu`. Con questa opzione Bayerz non passa al
  processore, ma si ferma con un messaggio che dice cosa è andato storto.

Sul processore l'immagine è la stessa, ci vuole solo più tempo.

## La camera oscura dice «La GPU si è fermata»

Vuol dire che il driver ha riavviato la scheda grafica mentre Bayerz la stava usando. Può farlo
quando un lavoro dura troppo, o quando è la scheda stessa ad avere un problema. Tutto quello che
Bayerz aveva sulla scheda va perso, quindi la camera oscura riapre le stesse foto sul processore. Le
tue modifiche sono al sicuro, perché vengono salvate man mano che le fai. Bayerz continua a usare il
processore finché non lo riavvii.

Per evitarlo, Bayerz manda il lavoro alla scheda in piccole parti, così anche una scheda integrata
lenta non resta mai occupata tanto a lungo da far intervenire il driver. Se ti succede, segnalalo
con la riga scritta da `journalctl -k | grep -i hang`, il nome della tua scheda grafica e il suo
driver (`vulkaninfo --summary`).

## «not supported yet» (codice d'uscita 4)

Il file è valido, ma Bayerz non sa ancora leggerlo. Può venire da una fotocamera non supportata,
essere un DNG compresso in JPEG XL, o venire da un sensore con colori diversi da rosso, verde e blu.
Vedi [File supportati](file-formats/supported-files.md).

## «malformed or damaged» (codice d'uscita 3)

Il file è rovinato, o non è quello che dice il suo nome. Prova un altro file della stessa scheda di
memoria. Se il programma della fotocamera riesce ad aprirlo, segnalalo.

## Nella camera oscura le modifiche sono bloccate

Bayerz non è riuscito a leggere il file delle modifiche della foto, perché è rovinato o perché l'ha
scritto un Bayerz più nuovo. Non lo sovrascriverà. `bayerz get photo.ORF` scrive il motivo e la
riga. Puoi correggere quella riga a mano, o spostare il file altrove per ricominciare da capo.

## La finestra per scegliere un file non si apre

`Ctrl+O` usa il portale del desktop (`xdg-desktop-portal` con il componente per il tuo desktop). Se
manca, la camera oscura mostra invece la Libreria, dove puoi aprire le foto della cartella con un
doppio clic. Puoi anche indicare le foto quando avvii Bayerz: `bayerz darkroom *.ORF`.

## Un'impostazione non viene conservata

Le impostazioni vengono salvate in `~/.config/bayerz/settings.zon`. Se Bayerz non può scrivere in
quella cartella, la camera oscura lo segnala una volta nel suo
[registro](darkroom/settings.md#the-log) e conserva le tue impostazioni solo finché non la chiudi.
Vedi [settings.zon](file-formats/settings.md).

## `bayerz update` si rifiuta

- Se hai compilato Bayerz dal codice, `update` non lo tocca. Aggiorna il codice con `git` e compila
  di nuovo.
- La firma della versione va verificata, e per farlo serve `minisign`: installalo.
- `bayerz update --rollback` ti riporta sempre alla versione che avevi.

## Segnalare un bug

Nella camera oscura apri il menu a ingranaggio e scegli **Segnala un problema…** (lo trovi anche con
`Ctrl+K` e in Impostazioni → Registro). Dopo una chiusura improvvisa, Bayerz ti propone la stessa
segnalazione all'avvio successivo. Puoi leggerla tutta prima di fare qualsiasi cosa. Contiene la
versione, il tuo sistema e la scheda grafica, l'errore se c'è stato e le ultime righe del
[registro](darkroom/settings.md#the-log), senza i nomi delle tue foto. Se vuoi, aggiungi una riga su
cosa stavi facendo, poi scegli:

- **Apri GitHub** per aprire il browser su una nuova segnalazione già compilata. Leggila, poi
  inviala. Serve un account GitHub, e chiunque può leggere quello che scrivi lì.
- **Copia** per mettere la segnalazione negli appunti.
- **Salva con il registro completo…** per scrivere un file di testo con tutto il contenuto del
  registro. Allegalo quando la segnalazione da sola non basta.

Bayerz non invia mai nulla da solo. Se riesci a ripetere il problema, prima metti il registro su
*Dettagliato* (Impostazioni → Registro), poi rifallo una volta.

Apri una segnalazione su GitHub con il comando che hai usato, quello che ha scritto, il risultato di
`bayerz version`, la tua scheda grafica e, se puoi condividerlo, il file RAW. Se il codice d'uscita
è 70, è stato Bayerz a non liberare della memoria. È sempre un bug, quindi segnalalo.
