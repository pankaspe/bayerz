# Lavorare con i file

Come rinominare, copiare, spostare ed eliminare le foto senza perdere le modifiche.

Fai **clic destro** su una foto per aprire il suo menu. Se non era selezionata viene prima
selezionata; se le foto selezionate sono più di una, il menu vale per tutte:

| Voce | Cosa fa |
|---|---|
| **Apri** | Apre in schede la foto, o tutte quelle selezionate. |
| **Mostra nel gestore dei file** | Apre la sua cartella nel tuo gestore dei file, con la foto selezionata. |
| **Copia il percorso** | Copia negli appunti il percorso completo della foto (una riga per foto). |
| **Esporta…** (`Ctrl+E`) | Esporta la selezione in secondo piano: vedi [Esportare dalla Libreria](../darkroom/export.md#exporting-from-the-library). |
| **Rinomina…** (`F2`) | Dà un nuovo nome alla foto. |
| **Copia in una cartella…** | Copia la selezione in una cartella a tua scelta. |
| **Sposta in una cartella…** | Sposta la selezione in una cartella a tua scelta. |
| **Sposta nel Cestino** (`Canc`) | Mette la selezione nel Cestino. |
| **Elimina definitivamente…** (`Maiusc+Canc`) | Elimina la selezione per sempre, dopo averti chiesto conferma. |

Il menu di una cartella ha **Apri cartella**, **Mostra nel gestore dei file**, **Copia il percorso**,
**Rinomina…** e **Sposta nel Cestino** (vedi [Cartelle](folders.md#folders)). Con un clic destro in
un punto vuoto trovi **Nuova cartella…**.

Qualunque cosa tu faccia a una foto, **le modifiche la seguono**: il file delle modifiche
(`NAME.ORF.bz`) viene rinominato, copiato, spostato o eliminato insieme a lei. Anche il [JPEG dello
stesso scatto](overview.md#a-raw-and-its-jpeg) segue il suo RAW, e quando li rinomini, li copi o li
sposti o vanno entrambi, o non va nessuno dei due. Gli altri file non c'entrano, quindi un `.xmp`
creato da un altro programma resta dov'è. Se la foto è aperta in una scheda, prima la scheda viene
chiusa (tranne quando la copi).

**Rinominare.** `F2` ti chiede il nuovo nome. L'estensione resta la stessa, che tu la scriva o no.
Se nella cartella c'è già un file con quel nome, Bayerz lo rifiuta e non cambia nulla.

**Copiare e spostare.** La cartella si sceglie nella finestra del tuo desktop. Le foto vengono poi
copiate in secondo piano, una dopo l'altra, mentre tu continui a lavorare. La barra sotto la griglia
mostra a che punto è («Copia in corso: 3 di 12»), e **Interrompi** interrompe tutto dopo la foto in corso. Alla
fine una riga ti dice quante foto sono state copiate, quante c'erano già e quante non è stato
possibile copiare, e perché.

- **Nulla viene mai sovrascritto.** Se nella cartella c'è già una foto con quel nome, restano
  entrambe come sono.
- **Ogni copia viene controllata.** Dopo averla scritta, Bayerz la rilegge e la confronta con
  l'originale byte per byte; se è diversa, la elimina e la conta tra quelle non riuscite. Le copie
  mantengono la data dell'originale.
- **Spostare** una foto sullo stesso disco è un semplice cambio di nome, ed è immediato. Verso un
  altro disco Bayerz fa prima una copia controllata, e solo dopo elimina l'originale.

**Il Cestino.** `Canc` mette le foto selezionate nel Cestino del tuo desktop, lo stesso del gestore
file, da cui puoi sempre ripristinarle. Le foto sul disco della tua cartella personale vanno nel
Cestino personale, quelle su un disco esterno nel Cestino di quel disco (`.Trash-1000`, nella
cartella principale), come fanno i gestori file. Se un disco non può avere un Cestino, Bayerz te lo
dice e lascia stare la foto.

**Eliminare definitivamente.** `Maiusc+Canc` elimina per sempre le foto e le loro modifiche, dopo
averti chiesto conferma. È già selezionato `Annulla`, quindi se premi `Invio` le foto restano. Se
con loro se ne vanno anche i JPEG degli stessi scatti, ti dice quanti sono.
