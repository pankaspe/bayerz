# Copiare e incollare le modifiche

Tutte le modifiche di una foto messe su un'altra, come una sola modifica che puoi annullare.

Nella camera oscura:

1. Sulla foto di cui ti piacciono le modifiche, premi `Ctrl+Maiusc+C` (o **Copia le modifiche** nella scheda Cronologia). La scheda
   Cronologia dice allora «Copiate: le modifiche di NOME».
2. Su un'altra foto, premi `Ctrl+Maiusc+V` (o **Incolla le modifiche**).

Le modifiche della foto diventano quelle copiate, tutte: ogni modulo, ogni istanza e la sua maschera. È una sola voce della sua cronologia
(«Incollate da NOME»), quindi `Ctrl+Z` le toglie in un colpo. La copia dura finché la finestra è aperta; puoi incollarla su quante foto vuoi.

> [!NOTE]
> Incollare sostituisce le modifiche, non le unisce. Per portarne solo una parte, come il bilanciamento del bianco di una sessione, usa un
> [preset](presets.md).

Dalla riga di comando, le modifiche di `other.ORF` (la sua variante attuale) su `photo.ORF`:

```console
bayerz edit photo.ORF paste other.ORF
```
