# Risolvere i problemi

Che cosa fare quando qualcosa non funziona, e come segnalare un bug.

## La foto viene sviluppata sul processore, non sulla scheda grafica

Dove è stata sviluppata una foto lo dicono la fine della riga di `render` e, nella camera oscura, il logo nella barra del titolo. Nella camera oscura un piccolo processore nella barra sotto la foto segna una foto sviluppata lì; ferma il puntatore sopra per sapere il motivo, fai clic per andare all'impostazione. Se hai una scheda grafica:

- Controlla che **Scheda grafica** nelle [impostazioni](darkroom/settings.md) non sia su Spento.
- Controlla che sia installato un driver Vulkan: `vulkaninfo --summary` dovrebbe elencare la tua scheda (RADV di Mesa per AMD, ANV per Intel, il driver proprietario per NVIDIA).
- `bayerz render photo.ORF -o test.jpg --backend gpu` fallisce con un messaggio invece di ripiegare sul processore, e dice che cosa è andato storto.

Il processore dà la stessa immagine, solo più lentamente.

## La camera oscura dice «La GPU si è fermata»

Il driver ha riavviato la scheda grafica mentre Bayerz la stava usando (può farlo quando un lavoro dura troppo, o quando è la scheda stessa a non funzionare). Tutto ciò che Bayerz aveva sulla scheda è perso, quindi la camera oscura riapre le stesse foto sul processore, con le tue modifiche: vengono salvate man mano che le fai. Resta sul
processore finché non riavvii Bayerz.

Bayerz manda lo sviluppo alla scheda in piccole parti, perché una scheda grafica integrata e lenta non resti mai occupata così a lungo da far rinunciare il suo driver. Se succede lo stesso, segnalalo con la riga che scrive `journalctl -k | grep -i hang`, il nome della tua scheda grafica e il suo driver (`vulkaninfo --summary`).

## «not supported yet» (codice d'uscita 4)

Il file è valido ma Bayerz non lo legge ancora: un'altra marca di fotocamera, un DNG compresso in JPEG XL, un sensore con colori diversi da rosso, verde e blu. Vedi [File supportati](file-formats/supported-files.md).

## «malformed or damaged» (codice d'uscita 3)

Il file è rovinato, o non è ciò che dice il suo nome. Prova un altro file della stessa scheda di memoria; se il programma della fotocamera lo apre, segnalalo.

## Nella camera oscura le modifiche sono bloccate

Il file delle modifiche della foto non si è potuto leggere (è rovinato, o scritto da un Bayerz più nuovo). Non viene mai sovrascritto. `bayerz get photo.ORF` scrive il motivo e la riga; correggi la riga a mano, o sposta il file altrove per ricominciare da capo.

## La finestra per scegliere un file non si apre

`Ctrl+O` usa il portale del desktop (`xdg-desktop-portal` con la parte del tuo desktop). Senza, la camera oscura mostra invece la Libreria: l'elenco delle foto della cartella, da aprire con un doppio clic. Puoi anche indicare le foto all'avvio: `bayerz darkroom *.ORF`.

## Un'impostazione non viene conservata

Le impostazioni sono scritte in `~/.config/bayerz/settings.zon`. Se in quella cartella non si può scrivere, la camera oscura lo dice una volta nel suo [registro](darkroom/settings.md#the-log) e continua a funzionare con le impostazioni di questa sessione. Vedi [settings.zon](file-formats/settings.md).

## `bayerz update` si rifiuta

- Una copia compilata dal codice non viene mai aggiornata: aggiornala con `git` e compila di nuovo.
- La firma della versione deve risultare giusta: installa `minisign`.
- `bayerz update --rollback` torna sempre alla versione che avevi.

## Segnalare un bug

Dalla camera oscura: menu a ingranaggio → **Segnala un problema…** (o `Ctrl+K`, o Impostazioni → Registro). Dopo una chiusura improvvisa, l'avvio successivo offre da solo la stessa segnalazione. La vedi tutta: la versione, il tuo sistema e la scheda grafica, l'errore se c'è stato e le ultime righe del
[registro](darkroom/settings.md#the-log), senza i nomi delle tue foto. Aggiungi una riga su che cosa stavi facendo, se vuoi, poi:

- **Apri GitHub** apre il browser su una nuova segnalazione già compilata: leggila, poi inviala. Serve un account GitHub, e chiunque può leggere ciò che c'è scritto.
- **Copia** mette la segnalazione negli appunti.
- **Salva con tutto il registro…** scrive un file di testo con tutto ciò che il registro contiene, da allegare alla segnalazione: aiuta quando questa da sola non dice abbastanza.

Bayerz non invia mai niente da solo. Se il problema si può ripetere, prima metti il registro su *Dettagliato* (Impostazioni → Registro) e rifallo una volta.

Apri una segnalazione su GitHub con il comando che hai dato, che cosa ha scritto, `bayerz version`, la tua scheda grafica e, se puoi condividerlo, il file RAW. Il codice d'uscita 70 vuol dire che Bayerz stesso ha perso memoria: è sempre un bug, segnalalo.
