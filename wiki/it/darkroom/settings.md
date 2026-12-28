# Impostazioni

Che cosa cambia la scheda Impostazioni, e dove viene conservato.

`Ctrl+,`, o **Impostazioni…** nel menu a ingranaggio, apre una scheda tutta sua, o ci torna se è già
aperta. La × o `Ctrl+W` la chiudono e mostrano la scheda da cui venivi; `Esc` non la lascia.

A sinistra ci sono le sezioni: **Aspetto** (tema, lingua, dimensione dell'interfaccia, densità, barra
laterale, animazioni), **Camera oscura** (dietro la foto, spazio intorno, cornice di valutazione,
indicatori di clipping, moduli aperti), **Libreria** (miniature), **Esportazione** (profilo colore) e
**Registro**. Ogni modifica ha effetto subito; non c'è niente da salvare. Da tastiera, `↑` e `↓`
scorrono sezioni e impostazioni, `Invio` apre una sezione, `←` e `→` cambiano una scelta.

## La foto d'esempio

Accanto ad Aspetto e Camera oscura (sopra le impostazioni in una finestra stretta) una piccola foto
mostra le tue scelte mentre le fai: che cosa c'è dietro, lo spazio intorno, e le sue alte luci e ombre
tagliate segnate a colori o a strisce. **Cornice di valutazione**, sotto la foto, la mette nella
cornice bianca su grigio al 18 %, come fa `A` nella camera oscura; anche scegliere la larghezza della
cornice la mostra.

## Le impostazioni

| Impostazione | Scelte |
| --- | --- |
| Lingua | Automatica (di base: la lingua del sistema, da `LC_ALL`, `LC_MESSAGES`, `LANG` o `LANGUAGE`; inglese se quella del sistema non è tra le lingue di Bayerz), English o Italiano. Il cambio è immediato. L'italiano scrive i decimali con la virgola (`+0,37 EV`) e chiama i tasti come sulla tastiera italiana (Maiusc, Invio, Canc). Nomi dei file, file delle modifiche, file dei preset, riga di comando e i suoi messaggi restano in inglese |
| Tema | Grigio chiaro, medio o scuro (di base scuro) |
| Dimensione dell'interfaccia | 90, 100 (di base), 110, 125 o 150 % della dimensione che chiede il tuo schermo: testo, pulsanti e pannelli. La foto tiene i suoi pixel, nello spazio che resta. Se nel tuo desktop lo schermo è impostato su una frazione (125 %, 150 %) Bayerz la segue, e questa si aggiunge |
| Densità | Normale (di base) o compatta: nella barra laterale i cursori, le righe dei livelli e i pulsanti stanno più vicini, così ce ne stanno di più senza scorrere. Il testo resta della stessa dimensione e niente da premere è sotto i 24 pixel |
| Barra laterale | A destra (di base) o a sinistra della foto, e delle foto della Libreria. Il pannello delle maschere la segue, sempre tra la barra e la foto |
| Navigatore | Mostrato (di base) o nascosto: la [foto intera, in piccolo](viewing.md#the-navigator), sopra quella ingrandita (`N`) |
| Indicatori di clipping | A colori (di base) o a strisce |
| Dietro la foto | Grigio al 18 % (di base), il grigio del tema, nero o bianco; la Libreria tiene il tema |
| Spazio attorno alla foto | 12, 24 (di base) o 40 pixel |
| Cornice di valutazione | La larghezza della cornice bianca: 3, 6 o 10 % (di base) del lato corto |
| Moduli aperti | Uno alla volta (di base: il modulo aperto in primo piano, vedi [la barra laterale](sidebar.md#one-module-at-a-time)) o quanti vuoi |
| Scheda grafica | Automatica (di base: la migliore che c'è), Spenta (il processore sviluppa le foto e disegna la finestra: più lento, la stessa foto) o una delle tue schede per nome. Sotto, quella in uso adesso. La scelta vale dal prossimo avvio di Bayerz |
| Profilo colore di esportazione | sRGB (di base), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 o CMYK (stampa su carta patinata): in che cosa vengono scritte le foto, se un'esportazione non dice altro. La camera oscura mostra sempre sRGB. `bayerz render` segue solo `--profile` |
| Animazioni | Mostrate (di base) o ridotte. Mostrate: i moduli si aprono e chiudono scorrendo, il pannello delle maschere entra accanto alla foto, menu e finestre sfumano, una foto mostrata in grande cresce dalla sua miniatura, tutto in circa 0,15 s; quello che scorri con il touchpad continua un poco quando alzi le dita. Ridotte: tutto appare e scompare subito, e lo scorrimento si ferma con le dita |
| Miniature della Libreria | Quelle di Bayerz (di base: ogni foto sviluppata in piccolo con le sue modifiche) o le anteprime della fotocamera (più rapide, con l'aspetto della fotocamera, senza modifiche); vedi [la Libreria](../library/grid.md) |
| Registro: cosa registra | Solo errori (di base) o dettagliato; vedi [Il registro](#il-registro) |

## Il registro

Bayerz tiene un registro sul tuo computer, `bayerz.log` in `$XDG_STATE_HOME/bayerz` o
`~/.local/state/bayerz`, così un problema lascia una traccia anche quando Bayerz non è stato avviato
da un terminale. **Non viene mai inviato da nessuna parte.** Occupa al massimo circa 1 MB: quando il
file è pieno diventa `bayerz.1.log`, e quello di prima sparisce.

- **Solo errori**: errori, avvisi, quando Bayerz è stato aperto e chiuso, la sua versione, il tuo
  sistema e la scheda grafica, e un arresto anomalo con il punto del programma in cui è successo.
- **Dettagliato** aggiunge i moduli e gli strumenti che usi, ogni passo delle modifiche, quanto è
  durato lo sviluppo e tutto ciò che ha fatto aspettare la finestra. Accendilo per capire qualcosa di
  lento o strano, rifallo succedere, poi salva il registro.

**Salva il registro…** chiede una cartella e ci scrive `bayerz-log-DATA.txt`, un file di testo che
puoi leggere prima di darlo a qualcuno. Lì dentro le tue foto sono `photo-1.ORF`, `photo-2.ORF`… (la
stessa foto ha sempre lo stesso numero), le cartelle `folder-1`, e la tua cartella personale e il nome
utente non compaiono. Il registro nella sua cartella contiene invece nomi e percorsi delle foto: dai
la copia salvata.

## Dove sono conservate

Queste impostazioni, la larghezza della barra laterale e il grafico in cima vengono ricordati per la
volta dopo, in `settings.zon` nella cartella di Bayerz: `$XDG_CONFIG_HOME/bayerz` o
`~/.config/bayerz`. Vedi [settings.zon](../file-formats/settings.md).

Le opzioni date a `bayerz darkroom` dalla riga di comando (`--language`, `--theme`, `--stripes`…)
valgono solo per quell'avvio e non vengono mai salvate.
