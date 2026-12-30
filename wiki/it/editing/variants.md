# Varianti

Conserva più versioni della stessa foto in un solo file delle modifiche.

Una foto può avere più varianti, per esempio una versione naturale e una più decisa, o una a colori
e una in bianco e nero. Ognuna ha le sue modifiche, la sua cronologia e le sue istantanee. Una di
loro è la variante attuale: è quella che vedi nella camera oscura e che usano tutti i comandi, se
non ne indichi un'altra.

## Nella camera oscura

Le varianti sono in cima alla scheda Cronologia. Fai clic su una per passare a quella, o clic destro
per rinominarla o eliminarla. Per iniziarne una nuova da una modifica o da un'istantanea, scegli
**Nuova variante da questa**.

## Dalla riga di comando

```console
bayerz variant photo.ORF create punchy
photo.ORF.bz: created punchy from default; current: punchy

bayerz variant photo.ORF
  default  2 instances, 3 changes
* punchy   2 instances, 3 changes
```

`create` copia la variante attuale, cronologia compresa (o un'altra, con `--from`), e rende attuale
la copia. `switch` passa a un'altra variante, `rename` ne cambia il nome e `delete` ne elimina una,
tranne l'ultima rimasta. Una foto senza file delle modifiche ha una sola variante vuota, `default`.
I nomi hanno da 1 a 32 caratteri tra `a-z 0-9 _ -` e cominciano con una lettera.

Tutti i comandi che leggono le modifiche accettano `--variant NAME`:

```console
bayerz edit photo.ORF --variant default set exposure.ev=0.3
bayerz render photo.ORF --variant punchy -o punchy.jpg
bayerz compare photo.ORF default punchy
```
