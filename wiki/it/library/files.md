# Lavorare con i file

Rinominare, copiare, spostare ed eliminare le foto, ognuna con le sue modifiche.

Un **clic destro** su una foto apre il suo menu (se la foto non è selezionata, prima la seleziona; su
una selezione, agisce su tutta):

| Voce | Che cosa fa |
|---|---|
| **Apri** | Apre la foto, o tutte quelle selezionate, in schede. |
| **Mostra nel gestore file** | Apre la sua cartella nel tuo gestore file, con la foto selezionata. |
| **Copia percorso** | Mette negli appunti il percorso completo della foto (una riga per foto). |
| **Esporta…** (`Ctrl+E`) | Esporta la selezione in secondo piano: vedi [Esportare dalla Libreria](../darkroom/export.md#exporting-from-the-library). |
| **Rinomina…** (`F2`) | Dà alla foto un nuovo nome. |
| **Copia in una cartella…** | Copia la selezione in una cartella che scegli. |
| **Sposta in una cartella…** | Sposta la selezione in una cartella che scegli. |
| **Sposta nel Cestino** (`Canc`) | Mette la selezione nel Cestino. |
| **Elimina definitivamente…** (`Maiusc+Canc`) | Elimina per sempre la selezione, dopo averlo chiesto. |

Il menu di una cartella ha **Apri cartella**, **Mostra nel gestore file**, **Copia percorso**, **Rinomina…** e
**Sposta nel Cestino** (vedi [Cartelle](folders.md#folders)). Lo spazio vuoto ha **Nuova cartella…**.

Qualunque cosa tu faccia a una foto, **le sue modifiche la seguono**: il file delle modifiche
(`NAME.ORF.bz`) viene rinominato, copiato, spostato o eliminato insieme alla foto, così le modifiche non
perdono mai la loro foto. Anche il [JPEG dello stesso scatto](overview.md#a-raw-and-its-jpeg) segue il suo RAW: se lo
rinomini, copi o sposti, vanno entrambi o nessuno dei due. Nient'altro la segue: un `.xmp` di un altro programma resta un file a sé. Una foto aperta in una scheda viene prima chiusa (tranne per una copia).

**Rinominare.** `F2` chiede il nuovo nome; l'estensione resta com'è (riscriverla non fa danni). Un nome
già usato nella cartella viene rifiutato, e non cambia niente.

**Copiare e spostare.** La cartella si sceglie nella finestra del tuo desktop. Le foto vengono copiate in
secondo piano, una dopo l'altra, mentre continui a lavorare; la barra sotto la griglia dice a che punto è
(«Copio 3 di 12») e **Ferma** si ferma dopo la foto in corso. Poi una riga dice che cosa è stato fatto:
quante copiate, quante c'erano già, quante non è stato possibile copiare e perché.

- **Niente viene mai sovrascritto**: una foto il cui nome c'è già nella cartella resta dov'è, e così anche
  quella nella cartella.
- **Ogni copia viene controllata**: scritta sul disco, poi riletta e confrontata con l'originale byte per
  byte; una copia diversa viene eliminata e contata come non riuscita. La copia mantiene la data
  dell'originale.
- **Spostare** sullo stesso disco è un cambio di nome, immediato. Verso un altro disco è una copia
  controllata, e solo dopo l'originale viene eliminato.

**Il Cestino.** `Canc` mette le foto selezionate nel Cestino del tuo desktop, lo stesso che usa il tuo
gestore file: da lì si possono ripristinare. Una foto sul disco della tua cartella personale va nel
Cestino personale; una su un disco esterno va nel Cestino di quel disco (`.Trash-1000`, nella sua cartella
principale), come fanno i gestori file. Se un disco non può avere un Cestino viene detto, e la foto resta.

**Eliminare definitivamente.** `Maiusc+Canc` prima chiede (è già scelto `Annulla`, così `Invio` tiene le
foto), poi elimina per sempre le foto e le loro modifiche. Se se ne vanno anche i JPEG degli stessi scatti, dice quanti.
