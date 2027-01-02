# Fotocamere supportate

Le fotocamere con cui abbiamo provato Bayerz, e il risultato di ognuna.

<!-- Made by .claude/notes/cameras_it.py from the English page. -->

- **Verificata**: abbiamo letto e sviluppato ogni file di prova, e ogni valore è identico a quello che legge LibRaw. I file piccoli (sRAW e mRAW di Canon, M e S di Sony, lo small raw di Nikon) contengono pixel già finiti, che ogni programma scala a modo suo, quindi li abbiamo confrontati con la foto a dimensione piena.
- **Verificata, tranne…**: come sopra, ma la fotocamera può scrivere anche un tipo di RAW che Bayerz non apre: [High Efficiency](supported-files.md#nikon-high-efficiency) di Nikon, coperto da brevetti, o i nuovi file compressi di Sony. Imposta la fotocamera sulla compressione senza perdita, e le sue foto si aprono.
- **Si apre, non verificata**: le foto si aprono e si sviluppano, ma non abbiamo potuto confermare che i valori siano identici a quelli di un altro programma.
- **Non supportata**: la foto non si apre o non si può sviluppare. La sua scheda spiega perché e ti permette di segnalare la fotocamera.

Se una fotocamera non è nell'elenco, non l'abbiamo provata. Bayerz potrebbe riuscire a leggere un ORF, RW2, ARW, CR2, CR3, NEF, PEF, SRW o RAF di un altro modello, ma non può svilupparlo finché non ha i colori di quella fotocamera. Un DNG contiene i propri colori, quindi funzionano quasi tutte le fotocamere che ne scrivono uno, con un sensore Bayer, X-Trans o monocromatico, e anche i DNG lineari di telefoni e convertitori. I formati sono descritti in [File supportati](supported-files.md).

## Apple

| Fotocamera | File | Esito |
| --- | --- | --- |
| iPhone 12 Pro | DNG | Verificata |

## Canon

| Fotocamera | File | Esito |
| --- | --- | --- |
| Canon EOS 1000D | CR2 | Verificata |
| Canon EOS 100D | CR2 | Verificata |
| Canon EOS 1100D | CR2 | Verificata |
| Canon EOS 1200D | CR2 | Verificata |
| Canon EOS 1300D | CR2 | Verificata |
| Canon EOS 2000D | CR2 | Verificata |
| Canon EOS 200D | CR2 | Verificata |
| Canon EOS 200D II | CR3 | Verificata |
| Canon EOS 20D | CR2 | Verificata |
| Canon EOS 250D | CR3 | Verificata |
| Canon EOS 30D | CR2 | Verificata |
| Canon EOS 350D DIGITAL | CR2 | Verificata |
| Canon EOS 350D DIGITAL | DNG | Verificata |
| Canon EOS 4000D | CR2 | Verificata |
| Canon EOS 400D DIGITAL | CR2 | Verificata |
| Canon EOS 40D | CR2 | Verificata |
| Canon EOS 450D | CR2 | Verificata |
| Canon EOS 500D | CR2 | Verificata |
| Canon EOS 50D | CR2 | Verificata |
| Canon EOS 550D | CR2 | Verificata |
| Canon EOS 5D | CR2 | Verificata |
| Canon EOS 5D Mark II | CR2 | Verificata |
| Canon EOS 5D Mark III | CR2 | Verificata |
| Canon EOS 5D Mark IV | CR2 | Verificata |
| Canon EOS 5DS | CR2 | Verificata |
| Canon EOS 5DS R | CR2 | Verificata |
| Canon EOS 600D | CR2 | Verificata |
| Canon EOS 60D | CR2 | Verificata |
| Canon EOS 650D | CR2 | Verificata |
| Canon EOS 6D | CR2 | Verificata |
| Canon EOS 6D Mark II | CR2 | Verificata |
| Canon EOS 700D | CR2 | Verificata |
| Canon EOS 70D | CR2 | Verificata |
| Canon EOS 750D | CR2 | Verificata |
| Canon EOS 760D | CR2 | Verificata |
| Canon EOS 77D | CR2 | Verificata |
| Canon EOS 7D | CR2 | Verificata |
| Canon EOS 7D Mark II | CR2 | Verificata |
| Canon EOS 800D | CR2 | Verificata |
| Canon EOS 80D | CR2 | Verificata |
| Canon EOS 850D | CR3 | Verificata |
| Canon EOS 90D | CR3 | Verificata |
| Canon EOS DIGITAL REBEL XSi | CR2 | Verificata |
| Canon EOS DIGITAL REBEL XT | CR2 | Verificata |
| Canon EOS DIGITAL REBEL XTi | CR2 | Verificata |
| Canon EOS Kiss Digital N | CR2 | Verificata |
| Canon EOS Kiss F | CR2 | Verificata |
| Canon EOS KISS M | CR3 | Verificata |
| Canon EOS Kiss X3 | CR2 | Verificata |
| Canon EOS Kiss X4 | CR2 | Verificata |
| Canon EOS Kiss X80 | CR2 | Verificata |
| Canon EOS Kiss X9 | CR2 | Verificata |
| Canon EOS M | CR2 | Verificata |
| Canon EOS M10 | CR2 | Verificata |
| Canon EOS M100 | CR2 | Verificata |
| Canon EOS M2 | CR2 | Verificata |
| Canon EOS M200 | CR3 | Verificata |
| Canon EOS M3 | CR2 | Verificata |
| Canon EOS M5 | CR2 | Verificata |
| Canon EOS M50 | CR3 | Verificata |
| Canon EOS M50m2 | CR3 | Verificata |
| Canon EOS M6 | CR2 | Verificata |
| Canon EOS M6 Mark II | CR3 | Verificata |
| Canon EOS R | CR3 | Verificata |
| Canon EOS R10 | CR3 | Verificata |
| Canon EOS R100 | CR3 | Verificata |
| Canon EOS R3 | CR3 | Verificata |
| Canon EOS R5 | CR3 | Verificata |
| Canon EOS R50 | CR3 | Verificata |
| Canon EOS R50 V | CR3 | Verificata |
| Canon EOS R5m2 | CR3 | Verificata |
| Canon EOS R6 | CR3 | Verificata |
| Canon EOS R6 Mark III | CR3 | Verificata |
| Canon EOS R6m2 | CR3 | Verificata |
| Canon EOS R7 | CR3 | Verificata |
| Canon EOS R8 | CR3 | Verificata |
| Canon EOS REBEL SL1 | CR2 | Verificata |
| Canon EOS Rebel SL2 | CR2 | Verificata |
| Canon EOS Rebel SL3 | CR3 | Verificata |
| Canon EOS Rebel T100 | CR2 | Verificata |
| Canon EOS REBEL T1i | CR2 | Verificata |
| Canon EOS REBEL T2i | CR2 | Verificata |
| Canon EOS REBEL T3 | CR2 | Verificata |
| Canon EOS REBEL T3i | CR2 | Verificata |
| Canon EOS REBEL T4i | CR2 | Verificata |
| Canon EOS REBEL T5 | CR2 | Verificata |
| Canon EOS REBEL T5i | CR2 | Verificata |
| Canon EOS Rebel T6 | CR2 | Verificata |
| Canon EOS Rebel T6i | CR2 | Verificata |
| Canon EOS Rebel T6s | CR2 | Verificata |
| Canon EOS Rebel T7 | CR2 | Verificata |
| Canon EOS REBEL T7i | CR2 | Verificata |
| Canon EOS Rebel T7i | CR2 | Verificata |
| Canon EOS RP | CR3 | Verificata |
| Canon EOS-1D Mark II N | CR2 | Verificata |
| Canon EOS-1D Mark III | CR2 | Verificata |
| Canon EOS-1D Mark IV | CR2 | Verificata |
| Canon EOS-1D X | CR2 | Verificata |
| Canon EOS-1D X Mark II | CR2 | Verificata |
| Canon EOS-1D X Mark III | CR3 | Verificata |
| Canon PowerShot G1 X | CR2 | Verificata |
| Canon PowerShot G1 X Mark II | CR2 | Verificata |
| Canon PowerShot G1 X Mark III | CR2 | Verificata |
| Canon PowerShot G11 | CR2 | Verificata |
| Canon PowerShot G12 | CR2 | Verificata |
| Canon PowerShot G15 | CR2 | Verificata |
| Canon PowerShot G16 | CR2 | Verificata |
| Canon PowerShot G3 X | CR2 | Verificata |
| Canon PowerShot G5 X | CR2 | Verificata |
| Canon PowerShot G5 X Mark II | CR3 | Verificata |
| Canon PowerShot G7 X | CR2 | Verificata |
| Canon PowerShot G7 X Mark II | CR2 | Verificata |
| Canon PowerShot G7 X Mark III | CR3 | Verificata |
| Canon PowerShot G9 | CR2 | Verificata |
| Canon PowerShot G9 X | CR2 | Verificata |
| Canon PowerShot G9 X Mark II | CR2 | Verificata |
| Canon PowerShot S100 | CR2 | Verificata |
| Canon PowerShot S100V | CR2 | Verificata |
| Canon PowerShot S110 | CR2 | Verificata |
| Canon PowerShot S120 | CR2 | Verificata |
| Canon PowerShot S2 IS | CR2 | Verificata |
| Canon PowerShot S95 | CR2 | Verificata |
| Canon PowerShot SX50 HS | CR2 | Verificata |
| Canon PowerShot SX60 HS | CR2 | Verificata |
| Canon PowerShot SX70 HS | CR3 | Verificata |
| Canon PowerShot V1 | CR3 | Verificata |

## DJI

| Fotocamera | File | Esito |
| --- | --- | --- |
| FC3170 | DNG | Verificata |

## Fujifilm

| Fotocamera | File | Esito |
| --- | --- | --- |
| DBP for GX680 | RAF | Non supportata |
| FinePix F550EXR | RAF | Verificata |
| FinePix F770EXR | RAF | Verificata |
| FinePix HS30EXR | RAF | Verificata |
| FinePix HS33EXR | RAF | Verificata |
| FinePix HS50EXR | RAF | Verificata |
| FinePix S1 | RAF | Verificata |
| FinePix S100FS | RAF | Non supportata |
| FinePix S200EXR | RAF | Verificata |
| FinePix S3Pro | RAF | Non supportata |
| FinePix S5000 | RAF | Non supportata |
| FinePix S5200 | RAF | Non supportata |
| FinePix S5500 | RAF | Verificata |
| FinePix S5Pro | RAF | Non supportata |
| FinePix S6000fd | RAF | Non supportata |
| FinePix S6500fd | RAF | Non supportata |
| FinePix S7000 | RAF | Non supportata |
| FinePix S9500 | RAF | Non supportata |
| FinePix S9600 | RAF | Non supportata |
| FinePix SL1000 | RAF | Verificata |
| FinePix X100 | RAF | Verificata |
| FinePixS2Pro | RAF | Non supportata |
| GFX 100 | RAF | Verificata |
| GFX 50R | RAF | Verificata |
| GFX 50S | RAF | Verificata |
| GFX100 II | RAF | Verificata |
| GFX100RF | RAF | Verificata |
| GFX100S | RAF | Verificata |
| GFX100S II | RAF | Verificata |
| GFX50S II | RAF | Verificata |
| X-A1 | RAF | Verificata |
| X-A10 | RAF | Verificata |
| X-A2 | RAF | Verificata |
| X-A3 | RAF | Verificata |
| X-A5 | RAF | Verificata |
| X-A7 | RAF | Verificata |
| X-E1 | RAF | Verificata |
| X-E2 | RAF | Verificata |
| X-E2S | RAF | Verificata |
| X-E3 | RAF | Verificata |
| X-E4 | RAF | Verificata |
| X-E5 | RAF | Verificata |
| X-H1 | RAF | Verificata |
| X-H2 | RAF | Verificata |
| X-H2S | RAF | Verificata |
| X-M1 | RAF | Verificata |
| X-M5 | RAF | Verificata |
| X-Pro1 | RAF | Verificata |
| X-Pro2 | RAF | Verificata |
| X-Pro3 | RAF | Verificata |
| X-S1 | RAF | Verificata |
| X-S10 | RAF | Verificata |
| X-S20 | RAF | Verificata |
| X-T1 | RAF | Verificata |
| X-T10 | RAF | Verificata |
| X-T100 | RAF | Verificata |
| X-T2 | RAF | Verificata |
| X-T20 | RAF | Verificata |
| X-T200 | RAF | Verificata |
| X-T3 | RAF | Verificata |
| X-T30 | RAF | Verificata |
| X-T30 II | RAF | Verificata |
| X-T30 III | RAF | Verificata |
| X-T4 | RAF | Verificata |
| X-T5 | RAF | Verificata |
| X-T50 | RAF | Verificata |
| X10 | RAF | Verificata |
| X100F | RAF | Verificata |
| X100S | DNG | Verificata |
| X100S | RAF | Verificata |
| X100T | RAF | Verificata |
| X100V | RAF | Verificata |
| X100VI | RAF | Verificata |
| X20 | RAF | Verificata |
| X30 | RAF | Verificata |
| X70 | RAF | Verificata |
| XF1 | RAF | Verificata |
| XF10 | RAF | Verificata |
| XQ1 | RAF | Verificata |
| XQ2 | RAF | Verificata |

## Hasselblad

| Fotocamera | File | Esito |
| --- | --- | --- |
| Flash Sync | 3FR | Non supportata |
| Hasselblad H3D | 3FR | Non supportata |

## Leica

| Fotocamera | File | Esito |
| --- | --- | --- |
| C (Typ 112) | RWL | Verificata |
| C-Lux | RWL | Verificata |
| D-LUX (Typ 109) | RWL | Verificata |
| D-LUX 3 | RAW | Verificata |
| D-LUX 4 | RWL | Verificata |
| D-LUX 5 | RWL | Verificata |
| D-LUX 6 | RWL | Verificata |
| D-Lux 7 | RWL | Verificata |
| DIGILUX 3 | RAW | Verificata |
| LEICA CL | DNG | Verificata |
| LEICA M (Typ 240) | DNG | Verificata |
| LEICA M MONOCHROM (Typ 246) | DNG | Verificata |
| LEICA M10 | DNG | Verificata |
| LEICA M10-R | DNG | Verificata |
| LEICA Q (Typ 116) | DNG | Verificata |
| LEICA Q2 | DNG | Verificata |
| LEICA SL (Typ 601) | DNG | Verificata |
| LEICA SL2 | DNG | Verificata |
| LEICA X2 | DNG | Verificata |
| M Monochrom | DNG | Verificata |
| M8 Digital Camera | DNG | Verificata |
| M9 Digital Camera | DNG | Verificata |
| V-LUX (Typ 114) | RWL | Verificata |
| V-LUX 4 | RWL | Verificata |
| V-Lux 5 | RWL | Verificata |

## Nikon

| Fotocamera | File | Esito |
| --- | --- | --- |
| COOLPIX A | NEF | Verificata |
| COOLPIX A1000 | NRW | Verificata |
| COOLPIX B700 | NRW | Verificata |
| COOLPIX P1000 | NRW | Verificata |
| COOLPIX P1100 | NRW | Verificata |
| COOLPIX P330 | NRW | Verificata |
| COOLPIX P7700 | NRW | Verificata |
| COOLPIX P7800 | NRW | Verificata |
| COOLPIX P950 | NRW | Verificata |
| E5700 | NEF | Non supportata |
| E8400 | NEF | Verificata |
| E8800 | NEF | Verificata |
| NIKON 1 AW1 | NEF | Verificata |
| NIKON 1 J1 | NEF | Verificata |
| NIKON 1 J2 | NEF | Verificata |
| NIKON 1 J3 | NEF | Verificata |
| NIKON 1 J4 | NEF | Verificata |
| NIKON 1 J5 | NEF | Verificata |
| NIKON 1 S1 | NEF | Verificata |
| NIKON 1 V1 | NEF | Verificata |
| NIKON 1 V2 | NEF | Verificata |
| NIKON 1 V3 | NEF | Verificata |
| NIKON D100 | NEF | Verificata |
| NIKON D1H | NEF | Verificata |
| NIKON D1X | NEF | Non supportata |
| NIKON D200 | NEF | Verificata |
| NIKON D2H | NEF | Verificata |
| NIKON D2Hs | NEF | Verificata |
| NIKON D2X | NEF | Verificata |
| NIKON D2Xs | NEF | Verificata |
| NIKON D3 | NEF | Verificata |
| NIKON D300 | NEF | Verificata |
| NIKON D3000 | NEF | Verificata |
| NIKON D300S | NEF | Verificata |
| NIKON D3100 | NEF | Verificata |
| NIKON D3200 | NEF | Verificata |
| NIKON D3300 | NEF | Verificata |
| NIKON D3400 | NEF | Verificata |
| NIKON D3500 | NEF | Verificata |
| NIKON D3S | NEF | Verificata |
| NIKON D3X | NEF | Verificata |
| NIKON D4 | NEF | Verificata |
| NIKON D40 | NEF | Verificata |
| NIKON D40X | NEF | Verificata |
| NIKON D4S | NEF | Verificata |
| NIKON D5 | NEF | Verificata |
| NIKON D50 | NEF | Verificata |
| NIKON D500 | NEF | Verificata |
| NIKON D5000 | NEF | Verificata |
| NIKON D5100 | NEF | Verificata |
| NIKON D5200 | NEF | Verificata |
| NIKON D5300 | NEF | Verificata |
| NIKON D5500 | NEF | Verificata |
| NIKON D5600 | NEF | Verificata |
| NIKON D6 | NEF | Verificata |
| NIKON D60 | NEF | Verificata |
| NIKON D600 | NEF | Verificata |
| NIKON D610 | NEF | Verificata |
| NIKON D70 | NEF | Verificata |
| NIKON D700 | NEF | Verificata |
| NIKON D7000 | NEF | Verificata |
| NIKON D70s | NEF | Verificata |
| NIKON D7100 | NEF | Verificata |
| NIKON D7200 | NEF | Verificata |
| NIKON D750 | NEF | Verificata |
| NIKON D7500 | NEF | Verificata |
| NIKON D780 | NEF | Verificata |
| NIKON D80 | DNG | Si apre, non verificata |
| NIKON D80 | NEF | Verificata |
| NIKON D800 | NEF | Verificata |
| NIKON D800E | NEF | Verificata |
| NIKON D810 | NEF | Verificata |
| NIKON D850 | NEF | Verificata |
| NIKON D90 | NEF | Verificata |
| NIKON Df | NEF | Verificata |
| NIKON Z 30 | NEF | Verificata |
| NIKON Z 5 | NEF | Verificata |
| NIKON Z 50 | NEF | Verificata |
| NIKON Z 6 | NEF | Verificata |
| NIKON Z 6_2 | NEF | Si apre, non verificata |
| NIKON Z 7 | NEF | Verificata |
| NIKON Z 7_2 | NEF | Verificata |
| NIKON Z 8 | NEF | Verificata, tranne i file High Efficiency |
| NIKON Z 9 | NEF | Verificata, tranne i file High Efficiency |
| NIKON Z f | NEF | Verificata, tranne i file High Efficiency |
| NIKON Z fc | NEF | Verificata |
| NIKON Z50_2 | NEF | Verificata, tranne i file High Efficiency |
| NIKON Z5_2 | NEF | Verificata, tranne i file High Efficiency |
| NIKON Z6_3 | NEF | Verificata, tranne i file High Efficiency |

## OM System e Olympus

| Fotocamera | File | Esito |
| --- | --- | --- |
| E-1 | ORF | Verificata |
| E-10 | ORF | Verificata |
| E-20,E-20N,E-20P | ORF | Verificata |
| E-3 | ORF | Verificata |
| E-300 | ORF | Verificata |
| E-330 | ORF | Verificata |
| E-400 | ORF | Verificata |
| E-410 | ORF | Verificata |
| E-420 | ORF | Verificata |
| E-450 | ORF | Verificata |
| E-5 | ORF | Verificata |
| E-500 | ORF | Verificata |
| E-510 | ORF | Verificata |
| E-620 | ORF | Verificata |
| E-M1 | ORF | Verificata |
| E-M10 | ORF | Verificata |
| E-M10 Mark III | ORF | Verificata |
| E-M10MarkII | ORF | Verificata |
| E-M10MarkIV | ORF | Verificata |
| E-M1MarkII | ORF | Verificata |
| E-M1MarkIII | ORF | Verificata |
| E-M1X | ORF | Verificata |
| E-M5 | ORF | Verificata |
| E-M5MarkIII | ORF | Verificata |
| E-P1 | ORF | Verificata |
| E-P2 | ORF | Verificata |
| E-P3 | ORF | Verificata |
| E-P5 | ORF | Verificata |
| E-P7 | ORF | Verificata |
| E-PL1 | ORF | Verificata |
| E-PL10 | ORF | Verificata |
| E-PL2 | ORF | Verificata |
| E-PL3 | ORF | Verificata |
| E-PL5 | ORF | Verificata |
| E-PL6 | ORF | Verificata |
| E-PL7 | ORF | Verificata |
| E-PL8 | ORF | Verificata |
| E-PL9 | ORF | Verificata |
| E-PM1 | ORF | Verificata |
| E-PM2 | ORF | Verificata |
| OM-1 | ORF | Verificata |
| OM-1 | ORI | Verificata |
| OM-1MarkII | ORF | Verificata |
| OM-3 | ORF | Verificata |
| OM-5 | ORF | Verificata |
| OM-5MarkII | ORF | Verificata |
| PEN | ORF | Verificata |
| PEN-F | ORF | Verificata |

## Panasonic

| Fotocamera | File | Esito |
| --- | --- | --- |
| DC-FZ10002 | RW2 | Verificata |
| DC-FZ45 | RW2 | Verificata |
| DC-FZ80 | RW2 | Verificata |
| DC-FZ82 | RW2 | Verificata |
| DC-FZ83 | RW2 | Verificata |
| DC-G100 | RW2 | Verificata |
| DC-G9 | RW2 | Verificata |
| DC-G95 | RW2 | Verificata |
| DC-G9M2 | RW2 | Verificata |
| DC-GF10 | RW2 | Verificata |
| DC-GH5 | RW2 | Verificata |
| DC-GH5M2 | RW2 | Verificata |
| DC-GH5S | RW2 | Verificata |
| DC-GH6 | RW2 | Verificata |
| DC-GH7 | RW2 | Verificata |
| DC-GX800 | RW2 | Verificata |
| DC-GX9 | RW2 | Verificata |
| DC-L10 | RW2 | Verificata |
| DC-LX100M2 | RW2 | Verificata |
| DC-S1 | RW2 | Verificata |
| DC-S1H | RW2 | Verificata |
| DC-S1M2 | RW2 | Verificata |
| DC-S1M2ES | RW2 | Verificata |
| DC-S1R | RW2 | Verificata |
| DC-S1RM2 | RW2 | Verificata |
| DC-S5 | RW2 | Verificata |
| DC-S5M2 | RW2 | Verificata |
| DC-S5M2X | RW2 | Verificata |
| DC-S9 | RW2 | Verificata |
| DC-TZ202 | RW2 | Verificata |
| DC-TZ220D | RW2 | Verificata |
| DC-TZ90 | RW2 | Verificata |
| DC-TZ91 | RW2 | Verificata |
| DC-TZ95 | RW2 | Verificata |
| DC-TZ96 | RW2 | Verificata |
| DC-ZS300 | RW2 | Verificata |
| DMC-CM1 | RW2 | Verificata |
| DMC-FX150 | RW2 | Verificata |
| DMC-FZ100 | RW2 | Verificata |
| DMC-FZ1000 | RW2 | Verificata |
| DMC-FZ150 | RW2 | Verificata |
| DMC-FZ2000 | RW2 | Verificata |
| DMC-FZ2500 | RW2 | Verificata |
| DMC-FZ28 | RW2 | Verificata |
| DMC-FZ300 | RW2 | Verificata |
| DMC-FZ330 | RW2 | Verificata |
| DMC-FZ35 | RW2 | Verificata |
| DMC-FZ38 | RW2 | Verificata |
| DMC-FZ45 | RW2 | Verificata |
| DMC-FZ50 | RAW | Verificata |
| DMC-FZ70 | RW2 | Verificata |
| DMC-FZ8 | RAW | Verificata |
| DMC-G10 | RW2 | Verificata |
| DMC-G2 | RW2 | Verificata |
| DMC-G3 | RW2 | Verificata |
| DMC-G5 | RW2 | Verificata |
| DMC-G6 | RW2 | Verificata |
| DMC-G7 | RW2 | Verificata |
| DMC-G8 | RW2 | Verificata |
| DMC-GF1 | RW2 | Verificata |
| DMC-GF2 | RW2 | Verificata |
| DMC-GF6 | RW2 | Verificata |
| DMC-GF7 | RW2 | Verificata |
| DMC-GF8 | RW2 | Verificata |
| DMC-GH1 | RW2 | Verificata |
| DMC-GH2 | RW2 | Verificata |
| DMC-GH3 | RW2 | Verificata |
| DMC-GH4 | RW2 | Verificata |
| DMC-GM1 | RW2 | Verificata |
| DMC-GM1S | RW2 | Verificata |
| DMC-GM5 | RW2 | Verificata |
| DMC-GX1 | RW2 | Verificata |
| DMC-GX7 | RW2 | Verificata |
| DMC-GX8 | RW2 | Verificata |
| DMC-GX85 | RW2 | Verificata |
| DMC-LX1 | RAW | Verificata |
| DMC-LX10 | RW2 | Verificata |
| DMC-LX100 | RW2 | Verificata |
| DMC-LX15 | RW2 | Verificata |
| DMC-LX7 | RW2 | Verificata |
| DMC-TX1 | RW2 | Verificata |
| DMC-TZ100 | RW2 | Verificata |
| DMC-TZ101 | RW2 | Verificata |
| DMC-TZ110 | RW2 | Verificata |
| DMC-TZ60 | RW2 | Verificata |
| DMC-TZ61 | RW2 | Verificata |
| DMC-TZ70 | RW2 | Verificata |
| DMC-TZ80 | RW2 | Verificata |
| DMC-TZ81 | RW2 | Verificata |
| DMC-ZS100 | RW2 | Verificata |
| DMC-ZS40 | RW2 | Verificata |
| DMC-ZS60 | RW2 | Verificata |

## Pentax

| Fotocamera | File | Esito |
| --- | --- | --- |
| PENTAX \*ist D | PEF | Verificata |
| PENTAX \*ist DL | PEF | Verificata |
| PENTAX \*ist DS | PEF | Verificata |
| PENTAX 645D | DNG | Verificata |
| PENTAX 645D | PEF | Verificata |
| PENTAX 645Z | DNG | Verificata |
| PENTAX 645Z | PEF | Verificata |
| PENTAX K-01 | DNG | Verificata |
| PENTAX K-1 | DNG | Verificata |
| PENTAX K-1 | PEF | Verificata |
| PENTAX K-1 Mark II | DNG | Verificata |
| PENTAX K-1 Mark II | PEF | Verificata |
| PENTAX K-3 | DNG | Verificata |
| PENTAX K-3 | PEF | Verificata |
| PENTAX K-3 II | DNG | Verificata |
| PENTAX K-3 II | PEF | Verificata |
| PENTAX K-3 Mark III | DNG | Verificata |
| PENTAX K-3 Mark III | PEF | Verificata |
| PENTAX K-3 Mark III Monochrome | DNG | Verificata |
| PENTAX K-3 Mark III Monochrome | PEF | Verificata |
| PENTAX K-30 | DNG | Verificata |
| PENTAX K-5 | DNG | Verificata |
| PENTAX K-5 | PEF | Verificata |
| PENTAX K-5 II | DNG | Verificata |
| PENTAX K-5 II | PEF | Verificata |
| PENTAX K-5 II s | DNG | Verificata |
| PENTAX K-5 II s | PEF | Verificata |
| PENTAX K-50 | DNG | Verificata |
| PENTAX K-500 | DNG | Verificata |
| PENTAX K-7 | DNG | Verificata |
| PENTAX K-7 | PEF | Verificata |
| PENTAX K-70 | DNG | Verificata |
| PENTAX K-70 | PEF | Verificata |
| PENTAX K-r | DNG | Verificata |
| PENTAX K-r | PEF | Verificata |
| PENTAX K-S1 | DNG | Verificata |
| PENTAX K-S1 | PEF | Verificata |
| PENTAX K-S2 | DNG | Verificata |
| PENTAX K-S2 | PEF | Verificata |
| PENTAX K-x | DNG | Verificata |
| PENTAX K-x | PEF | Verificata |
| PENTAX K100D | PEF | Verificata |
| PENTAX K100D Super | PEF | Verificata |
| PENTAX K10D | DNG | Verificata |
| PENTAX K10D | PEF | Verificata |
| PENTAX K110D | PEF | Verificata |
| PENTAX K2000 | PEF | Verificata |
| PENTAX K200D | DNG | Verificata |
| PENTAX K200D | PEF | Verificata |
| PENTAX K20D | DNG | Verificata |
| PENTAX K20D | PEF | Verificata |
| PENTAX KF | PEF | Verificata |
| PENTAX KP | DNG | Verificata |
| PENTAX KP | PEF | Verificata |
| PENTAX MX-1 | DNG | Verificata |
| PENTAX Q | DNG | Verificata |
| PENTAX Q7 | DNG | Verificata |

## Ricoh

| Fotocamera | File | Esito |
| --- | --- | --- |
| GR | DNG | Verificata |
| GR II | DNG | Verificata |
| GXR | DNG | Verificata |
| RICOH GR III | DNG | Verificata |
| RICOH GR IIIx | DNG | Verificata |
| RICOH GX200 | DNG | Verificata |

## Samsung

| Fotocamera | File | Esito |
| --- | --- | --- |
| EK-GN120 | SRW | Verificata |
| EX1 | SRW | Verificata |
| EX2F | SRW | Verificata |
| GX-1L | PEF | Verificata |
| NX mini | SRW | Verificata |
| NX1 | SRW | Verificata |
| NX10 | SRW | Verificata |
| NX1000 | SRW | Verificata |
| NX11 | SRW | Verificata |
| NX1100 | SRW | Verificata |
| NX20 | SRW | Verificata |
| NX200 | SRW | Verificata |
| NX2000 | SRW | Verificata |
| NX210 | SRW | Verificata |
| NX30 | SRW | Verificata |
| NX300 | SRW | Verificata |
| NX3000 | SRW | Verificata |
| NX3300 | SRW | Verificata |
| NX5 | SRW | Verificata |
| NX500 | SRW | Verificata |
| SAMSUNG GX10 | DNG | Verificata |
| SAMSUNG GX20 | DNG | Verificata |
| SAMSUNG GX20 | DNG | Verificata |
| SM-S901E | DNG | Non supportata |
| SM-S908U1 | DNG | Verificata |
| WB2000 | SRW | Verificata |

## SEIKO EPSON CORP.

| Fotocamera | File | Esito |
| --- | --- | --- |
| R-D1 | ERF | Non supportata |

## Sony

| Fotocamera | File | Esito |
| --- | --- | --- |
| DSC-F828 | SRF | Non supportata |
| DSC-HX95 | ARW | Verificata |
| DSC-HX99 | ARW | Verificata |
| DSC-R1 | SR2 | Verificata |
| DSC-RX0 | ARW | Verificata |
| DSC-RX0M2 | ARW | Verificata |
| DSC-RX1 | ARW | Verificata |
| DSC-RX10 | ARW | Verificata |
| DSC-RX100 | ARW | Verificata |
| DSC-RX100M2 | ARW | Verificata |
| DSC-RX100M3 | ARW | Verificata |
| DSC-RX100M4 | ARW | Verificata |
| DSC-RX100M5 | ARW | Verificata |
| DSC-RX100M5A | ARW | Verificata |
| DSC-RX100M6 | ARW | Verificata |
| DSC-RX100M7 | ARW | Verificata |
| DSC-RX100M7A | ARW | Verificata |
| DSC-RX10M3 | ARW | Verificata |
| DSC-RX10M4 | ARW | Verificata |
| DSC-RX1R | ARW | Verificata |
| DSC-RX1RM2 | ARW | Verificata |
| DSC-RX1RM3 | ARW | Verificata |
| DSLR-A100 | ARW | Verificata |
| DSLR-A200 | ARW | Verificata |
| DSLR-A230 | ARW | Verificata |
| DSLR-A290 | ARW | Verificata |
| DSLR-A350 | ARW | Verificata |
| DSLR-A380 | ARW | Verificata |
| DSLR-A390 | ARW | Verificata |
| DSLR-A450 | ARW | Verificata |
| DSLR-A500 | ARW | Verificata |
| DSLR-A560 | ARW | Verificata |
| DSLR-A700 | ARW | Verificata |
| DSLR-A900 | ARW | Verificata |
| ILCA-68 | ARW | Verificata |
| ILCA-77M2 | ARW | Verificata |
| ILCA-99M2 | ARW | Verificata |
| ILCE-1 | ARW | Verificata |
| ILCE-1M2 | ARW | Verificata |
| ILCE-3000 | ARW | Verificata |
| ILCE-3500 | ARW | Verificata |
| ILCE-5000 | ARW | Verificata |
| ILCE-5100 | ARW | Verificata |
| ILCE-6000 | ARW | Verificata |
| ILCE-6001 | ARW | Verificata |
| ILCE-6100 | ARW | Verificata |
| ILCE-6300 | ARW | Verificata |
| ILCE-6400 | ARW | Verificata |
| ILCE-6400A | ARW | Verificata |
| ILCE-6500 | ARW | Verificata |
| ILCE-6600 | ARW | Verificata |
| ILCE-6700 | ARW | Verificata |
| ILCE-7 | ARW | Verificata |
| ILCE-7C | ARW | Verificata |
| ILCE-7CM2 | ARW | Verificata |
| ILCE-7CR | ARW | Verificata |
| ILCE-7M2 | ARW | Verificata |
| ILCE-7M3 | ARW | Verificata |
| ILCE-7M4 | ARW | Verificata |
| ILCE-7M5 | ARW | Verificata, tranne i suoi nuovi file compressi |
| ILCE-7R | ARW | Verificata |
| ILCE-7RM2 | ARW | Verificata |
| ILCE-7RM3 | ARW | Verificata |
| ILCE-7RM3A | ARW | Verificata |
| ILCE-7RM4 | ARW | Verificata |
| ILCE-7RM4A | ARW | Verificata |
| ILCE-7RM5 | ARW | Verificata |
| ILCE-7S | ARW | Verificata |
| ILCE-7SM2 | ARW | Verificata |
| ILCE-7SM3 | ARW | Verificata |
| ILCE-9 | ARW | Verificata |
| ILCE-9M2 | ARW | Verificata |
| ILCE-9M3 | ARW | Verificata |
| ILCE-QX1 | ARW | Verificata |
| ILME-FX2 | ARW | Verificata |
| ILME-FX3 | ARW | Verificata |
| ILME-FX30 | ARW | Verificata |
| NEX-3N | ARW | Verificata |
| NEX-5 | ARW | Verificata |
| NEX-5N | ARW | Verificata |
| NEX-5T | ARW | Verificata |
| NEX-6 | ARW | Verificata |
| NEX-C3 | ARW | Verificata |
| NEX-F3 | ARW | Verificata |
| SLT-A33 | ARW | Verificata |
| SLT-A35 | ARW | Verificata |
| SLT-A37 | ARW | Verificata |
| SLT-A55V | ARW | Verificata |
| SLT-A57 | ARW | Verificata |
| SLT-A58 | ARW | Verificata |
| SLT-A65V | ARW | Verificata |
| SLT-A77V | ARW | Verificata |
| SLT-A99V | ARW | Verificata |
| UMC-R10C | ARW | Verificata |
| ZV-1 | ARW | Verificata |
| ZV-1M2 | ARW | Verificata |
| ZV-E1 | ARW | Verificata |
| ZV-E10 | ARW | Verificata |
| ZV-E10M2 | ARW | Verificata |

## Colori noti, nessun file provato

E-M5MarkII, Canon EOS-1D Mark II, Canon PowerShot S90, COOLPIX P340, NIKON 1 S2, NIKON D1, PENTAX K-m, PENTAX \*ist DL2, NX100, NX300M, GX-1S, DC-GF9, DC-TZ200, DMC-LX2, DMC-LX3, DMC-LX5, DMC-FZ200, DMC-L1.

## Manca una fotocamera

1. Dai un file RAW a [raw.pixls.us](https://raw.pixls.us/), la raccolta usata da tutti i programmi liberi per i RAW. Tutto quello che contiene è pubblico in CC0, quindi chiunque può usarlo per qualsiasi scopo. Scegli una foto in cui non ci sia nulla di privato. Se il sito non risponde, usa [RawDB](https://rawdb.dnglab.org/upload): controlla ogni foto prima di pubblicarla, e le vuole ben esposte, alla luce del giorno, senza persone né auto.
2. Apri la foto in Bayerz e premi **Segnala su GitHub**, o apri a mano una [segnalazione](https://github.com/pankaspe/bayerz/issues/new) con il nome della fotocamera.
