# Requisiti di sistema

Cosa serve per usare Bayerz, cosa lo rende più comodo e come si comporta sui due computer su cui lo
proviamo.

Bayerz funziona anche su computer modesti: le foto vengono identiche, c'è solo da aspettare di più.
La differenza la fa soprattutto la scheda grafica, e subito dopo la dimensione delle foto.

## In breve

| | Minimi | Consigliati |
| --- | --- | --- |
| Sistema | Linux su x86-64, con glibc 2.28 o successiva | Lo stesso, con una distribuzione recente |
| Desktop | Wayland (la riga di comando funziona anche senza desktop) | Wayland |
| Processore | 2 core, x86-64-v2 (più o meno dal 2009 in poi) | 6 core o più, con AVX2 |
| Memoria | 4 GB | 16 GB |
| Grafica | Nessuna: fa tutto il processore | Una scheda dedicata con Vulkan 1.2 o successivo |
| Memoria grafica | Condivisa con il sistema | 4 GB per foto da 20-24 megapixel, 8 GB per gli High Res da 80 |
| Disco | 25 MB per il programma | Un SSD, con spazio per le miniature: da 0,3 a 0,5 MB a foto |

I requisiti minimi corrispondono più o meno al nostro portatile di prova, dove Bayerz funziona ma si
fa aspettare. Quelli consigliati sono una stima basata sulle misure qui sotto, perché non abbiamo
provato tutti i computer che stanno in mezzo.

## I due computer di prova

| | Portatile | Fisso |
| --- | --- | --- |
| Processore | Intel Core i3-8145U, 2 core | AMD Ryzen 7 5700G, 8 core |
| Memoria | 4 GB, condivisi con la grafica | 16 GB |
| Grafica | Intel UHD 620, dentro il processore | AMD Radeon RX 6650 XT, 8 GB |
| Un RAW da 20 MP in JPEG, sulla grafica | circa 6 s | 0,44 s |
| Lo stesso, solo sul processore | circa 5,6 s | 0,82 s |
| Una modifica sulla foto nella camera oscura | da 0,2 a 0,9 s | circa 0,01 s |
| Le miniature della Libreria, la prima volta | 0,65 s a foto | 0,11 s a foto |

Le misure si riferiscono a foto di una OM-1 e sono state prese con versioni diverse di Bayerz, dalla
0.4.6 alla 0.14.0.

Sul portatile il lavoro di tutti i giorni è accettabile: l'autore l'ha definito «più reattivo, tutto
sommato accettabile». A pesare è la [riduzione del rumore raw](../modules/denoise.md):
un'esportazione che la usa richiede circa 20 s sulla grafica del portatile e quasi un minuto sul suo
processore.

## Quanta memoria occupa una foto

Valori misurati sul fisso, sviluppando una foto in JPEG:

| Foto | Sulla scheda grafica | Sul processore |
| --- | --- | --- |
| 20 megapixel | 1,1 GB di memoria grafica, 0,1 GB di memoria | 0,6 GB di memoria |
| 80 megapixel (High Res) | 4,6 GB di memoria grafica (5,1 GB con la riduzione del rumore), 0,4 GB di memoria | 2,6 GB di memoria |

Se una foto non entra nella memoria della scheda grafica, la camera oscura la sviluppa sul
processore, senza che tu debba fare nulla. Tiene anche pronte le ultime foto che hai aperto, usando
fino a 1 GB.

## La scheda grafica

Dovrebbe andare bene qualsiasi scheda con un driver Vulkan 1.2 o successivo, capace di calcolare con
interi a 64 bit e indirizzi dei buffer, come fanno i driver attuali. **Provate**: AMD Radeon RX 6650
XT e Intel UHD 620, entrambe con Mesa. **Non ancora provate**: le schede NVIDIA.

Una grafica integrata lenta non sempre batte il processore. Sul portatile una foto semplice richiede
lo stesso tempo su entrambi, mentre con le maschere o la riduzione del rumore la grafica è da due a
tre volte più veloce. Puoi scegliere quale usare, e vedere quale è in uso, in
[Impostazioni](../darkroom/settings.md) → Camera oscura → Scheda grafica.

## Il sistema

- **Solo Wayland**: la finestra non funziona su X11. La riga di comando funziona ovunque.
- **Kernel**: meglio dal 5.13 in poi, perché da quella versione il programma che legge i RAW viene
  isolato anche con Landlock. Sui kernel più vecchi l'altra protezione (seccomp) gli impedisce
  comunque di accedere ai file e alla rete. Provato su 6.18 e 7.3.
- **AVX2**: l'installatore sceglie la versione adatta al tuo processore. Senza AVX2, tutto quello
  che gira sul processore richiede circa il doppio del tempo.
- **Windows e macOS**: non ancora.
