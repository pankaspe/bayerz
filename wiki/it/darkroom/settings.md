# Impostazioni

Cosa puoi cambiare in Bayerz, e dove vengono salvate le tue scelte.

Premi `Ctrl+,`, o scegli **Impostazioni…** nel menu a ingranaggio. Le impostazioni si aprono in una
scheda propria, e se è già aperta ci torni. Per chiuderla usa la × o `Ctrl+W`, e ritrovi la scheda
da cui venivi; `Esc` non la chiude.

A sinistra ci sono le sezioni: **Aspetto** (tema, lingua, dimensione dell'interfaccia, densità,
barra laterale, animazioni), **Camera oscura** (dietro la foto, spazio intorno, cornice di
valutazione, indicatori di clipping, moduli aperti), **Libreria** (miniature), **Esportazione**
(profilo colore) e **Registro**. Ogni modifica ha effetto subito e non c'è nulla da salvare. Da
tastiera, `↑` e `↓` scorrono sezioni e impostazioni, `Invio` apre una sezione, `←` e `→` cambiano
una scelta.

## La foto d'esempio

Accanto ad Aspetto e Camera oscura (o sopra, se la finestra è stretta) una piccola foto mostra
l'effetto delle tue scelte mentre le fai: lo sfondo, lo spazio intorno, le alte luci bruciate e le
ombre chiuse segnate a colori o a strisce. **Cornice di valutazione**, sotto la foto, la mette nella
cornice bianca su grigio 18 %, come fa `A` nella camera oscura. La cornice compare anche mentre ne
scegli la larghezza.

## Le impostazioni

| Impostazione | Scelte |
| --- | --- |
| Lingua | Automatica (predefinita), English o Italiano. Automatica segue la lingua del sistema, da `LC_ALL`, `LC_MESSAGES`, `LANG` o `LANGUAGE`, e usa l'inglese se Bayerz non la parla. Il cambio è immediato. In italiano i decimali hanno la virgola (`+0,37 EV`) e i tasti si chiamano come sulla tastiera italiana (Maiusc, Invio, Canc). Restano in inglese i nomi dei file, i file delle modifiche e dei preset, la riga di comando e i suoi messaggi |
| Tema | Grigio chiaro, medio o scuro (predefinito: scuro) |
| Dimensione dell'interfaccia | 90, 100 (predefinita), 110, 125 o 150 % della dimensione richiesta dal tuo schermo, per testo, pulsanti e pannelli. La foto mantiene i suoi pixel, nello spazio che resta. Se il tuo desktop ingrandisce lo schermo di una frazione (125 %, 150 %), Bayerz la rispetta e ci aggiunge questa |
| Densità | Normale (predefinita) o compatta. Con quella compatta i cursori, le righe dei livelli e i pulsanti della barra laterale sono più vicini, e vedi di più senza scorrere. Il testo resta della stessa dimensione, e nulla di quello che si preme è più piccolo di 24 pixel |
| Barra laterale | A destra (predefinita) o a sinistra, sia nella camera oscura sia nella Libreria. Il pannello delle maschere la segue, sempre tra la barra e la foto |
| Navigatore | Mostrato (predefinito) o nascosto. È la [foto intera in piccolo](viewing.md#the-navigator), che compare quando ingrandisci (`N`) |
| Indicatori di clipping | A colori (predefiniti) o a strisce |
| Dietro la foto | Grigio 18 % (predefinito), il grigio del tema, nero o bianco. La Libreria segue il tema |
| Spazio attorno alla foto | 12, 24 (predefinito) o 40 pixel |
| Cornice di valutazione | La larghezza della cornice bianca: 3, 6 o 10 % (predefinita) del lato corto |
| Moduli aperti | Uno alla volta (predefinito, con il modulo aperto in evidenza: vedi [la barra laterale](sidebar.md#one-module-at-a-time)) o quanti vuoi |
| Scheda grafica | Automatica (predefinita: la migliore disponibile), Spenta, o una delle tue schede per nome. Se è spenta, il processore sviluppa le foto e disegna la finestra: le foto sono le stesse, ma è più lento. Sotto la scelta vedi quale è in uso adesso. Il cambio vale dal prossimo avvio di Bayerz |
| Profilo colore di esportazione | sRGB (predefinito), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 o CMYK (stampa su carta patinata). Le foto vengono scritte in questo profilo, se nell'esportazione non ne scegli un altro. La camera oscura mostra sempre sRGB, e `bayerz render` segue solo `--profile` |
| Animazioni | Mostrate (predefinite) o ridotte. Se sono mostrate, i moduli si aprono e si chiudono scorrendo, il pannello delle maschere entra accanto alla foto, menu e finestre sfumano e una foto in grande cresce dalla sua miniatura, tutto in circa 0,15 s; lo scorrimento con il touchpad continua un poco quando sollevi le dita. Se sono ridotte, tutto compare e scompare di colpo, e lo scorrimento si ferma con le dita |
| Miniature della Libreria | Quelle di Bayerz (predefinite), con ogni foto sviluppata in piccolo insieme alle tue modifiche, o le anteprime della fotocamera, più rapide ma con lo stile della fotocamera e senza le tue modifiche. Vedi [la Libreria](../library/grid.md) |
| Registro: cosa registra | Solo errori (predefinito) o dettagliato. Vedi [Il registro](#il-registro) |

## Il registro

Bayerz tiene un registro sul tuo computer, così un problema lascia una traccia anche se non l'hai
avviato da un terminale. È il file `bayerz.log`, in `$XDG_STATE_HOME/bayerz` o
`~/.local/state/bayerz`. **Non viene mai inviato da nessuna parte.** Occupa al massimo circa 1 MB:
quando il file è pieno diventa `bayerz.1.log` e prende il posto di quello precedente.

- **Solo errori** registra errori e avvisi, quando Bayerz è stato aperto e chiuso, la sua versione,
  il tuo sistema, la scheda grafica e, in caso di arresto anomalo, il punto del programma in cui è
  avvenuto.
- **Dettagliato** registra anche i moduli e gli strumenti che usi, ogni passaggio delle modifiche,
  quanto è durato lo sviluppo e tutto quello che ha fatto aspettare la finestra. Se qualcosa è lento
  o strano, attivalo, fai in modo che succeda di nuovo e salva il registro.

**Salva il registro…** ti chiede una cartella e ci scrive `bayerz-log-DATA.txt`, un file di testo
che puoi leggere prima di darlo a qualcuno. In questa copia le tue foto si chiamano `photo-1.ORF`,
`photo-2.ORF`… (la stessa foto ha sempre lo stesso numero), le cartelle `folder-1`, e non compaiono
né la tua cartella personale né il tuo nome utente. Il registro originale invece contiene i nomi e i
percorsi delle foto, quindi condividi sempre la copia salvata.

## Dove vengono salvate

Bayerz conserva queste impostazioni in `settings.zon`, insieme alla larghezza della barra laterale e
al grafico che hai scelto. Il file si trova nella sua cartella, `$XDG_CONFIG_HOME/bayerz` o
`~/.config/bayerz`, ed è descritto in [settings.zon](../file-formats/settings.md).

Le opzioni che indichi a `bayerz darkroom` dalla riga di comando (`--language`, `--theme`,
`--stripes`…) valgono solo per quell'avvio e non vengono mai salvate.
