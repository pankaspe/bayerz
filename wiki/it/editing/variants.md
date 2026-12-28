# Varianti

Più versioni della stessa foto in un solo file delle modifiche.

Un file delle modifiche contiene una o più varianti: una versione naturale e una più decisa, una a colori e una in bianco e nero. Ognuna ha le sue modifiche, la sua
cronologia e le sue istantanee. Una è quella attuale: quella che la camera oscura mostra e che ogni comando usa, se non gli dici altro.

## Nella camera oscura

Le varianti sono in cima alla scheda Cronologia: un clic passa a una; clic destro per rinominarla o eliminarla. **Nuova variante da questa**, su una modifica o
un'istantanea, ne comincia una da quel punto.

## Dalla riga di comando

```console
bayerz variant photo.ORF create punchy
photo.ORF.bz: created punchy from default; current: punchy

bayerz variant photo.ORF
  default  2 instances, 3 changes
* punchy   2 instances, 3 changes
```

`create` copia la variante attuale (o un'altra con `--from`), cronologia compresa, e rende attuale la copia. `switch` cambia quella attuale, `rename` dà a una un altro nome, `delete`
ne toglie una (non l'ultima). Una foto senza file delle modifiche ha una sola variante vuota, `default`. I nomi hanno da 1 a 32 caratteri tra `a-z 0-9 _ -` e cominciano con una
lettera.

Ogni comando che legge le modifiche accetta `--variant NAME`:

```console
bayerz edit photo.ORF --variant default set exposure.ev=0.3
bayerz render photo.ORF --variant punchy -o punchy.jpg
bayerz compare photo.ORF default punchy
```
