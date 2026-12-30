# Copiare e incollare le modifiche

Metti tutte le modifiche di una foto su un'altra, in un solo passo che puoi annullare.

Nella camera oscura:

1. Sulla foto di cui ti piacciono le modifiche, premi `Ctrl+Maiusc+C` (o **Copia le modifiche**
   nella scheda Cronologia). Nella scheda compare «Copiate: le modifiche di NOME».
2. Su un'altra foto, premi `Ctrl+Maiusc+V` (o **Incolla le modifiche**).

La seconda foto prende tutte le modifiche, con ogni modulo, ogni istanza e la sua maschera. Nella
sua cronologia è una sola voce («Incollate da NOME»), quindi basta un `Ctrl+Z` per tornare indietro.
Puoi incollare su quante foto vuoi, finché la finestra resta aperta.

> [!NOTE]
> Quando incolli, le modifiche che la foto aveva vengono sostituite. Se vuoi portarne solo una
> parte, come il bilanciamento del bianco di una sessione, usa un [preset](presets.md).

Dalla riga di comando, così metti le modifiche di `other.ORF` (la sua variante attuale) su
`photo.ORF`:

```console
bayerz edit photo.ORF paste other.ORF
```
