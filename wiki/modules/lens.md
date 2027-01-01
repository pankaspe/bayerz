# Lens

Corrects the lens's distortion and dark corners with the data the camera recorded in the file, so
straight lines are straight, the light is even, and the framing matches the camera's own JPEG.

**In the darkroom:** DEVELOP, row **Lens** (Raw) · **Key** `lens` · runs once · on by default ·
no mask

## What it does

Many small lenses, above all the zooms and wide primes of Micro Four Thirds, are designed to be
corrected by the camera. On their own they bend straight lines slightly (outwards in a **barrel**
distortion, inwards in a **pincushion**) and leave the corners darker (**vignetting**). The camera
knows which lens is mounted and writes in every RAW file how to correct both. It uses those numbers
to make its own JPEG, and Bayerz uses the same ones.

- **Distortion**: each point of the photo is taken from where the lens drew it. Correcting a barrel
  pulls the corners outwards, so the picture is trimmed slightly, exactly as much as in the camera's
  JPEG, with no empty or stretched edges. On an OM-1 with the 17 mm f/1.8 the corners move by about
  250 px.
- **Vignetting**: the light is raised towards the corners by as much as the lens lowered it, which
  for the 17 mm at f/1.8 is about 1.9 EV. If the camera has already evened out the light itself (its
  "shading compensation"), the file says so and Bayerz adds nothing.

Bayerz corrects only what the file records. If it records neither, the photo is left as it is and
the row tells you.

## When to use it

Leave it on. Turn **Distortion** off if you like the curved lines in a photo (a fisheye look), if
you want to correct an architecture shot by hand, or to see the whole frame the sensor recorded.
Turn **Vignetting** off if you want the lens's natural falloff; for a stronger effect, add a
[vignette](vignette.md).

## Controls

| Control | Key | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| Distortion | `distortion` | on, off | on | Straight lines made straight again, the edges cut as the camera does |
| Vignetting | `vignetting` | on, off | on | The corners' light raised as much as the lens darkened them |

A line under the switches tells you what the file records: both, only one, or nothing.

## How it works

**What the file contains.** **Olympus and OM System** cameras write the distortion as three
coefficients and a scale. A point at distance r from the centre of the corrected picture (measured
in half-diagonals) lies at s·r·(1 + k1(sr)² + k2(sr)⁴ + k3(sr)⁶) in the recorded one. We compared
Bayerz's result with the camera's own JPEGs at 17 mm and 61 mm, and they agree within half a pixel
everywhere. The vignetting is written as sixteen gains from the centre to the corner, and Bayerz
fits a smooth curve to them.

**Panasonic** cameras write the distortion the other way round. A point of the recorded picture at
distance u from the sensor's centre (measured in the sensor's half-diagonals) lies at scale·u·(1 +
a·u² + b·u⁴ + c·u⁶) in the corrected one, and a switch says whether to apply it. When Bayerz reads
the file it inverts this into the form above, to within a tenth of a pixel. The result agrees within
0.1 px with what Adobe's DNG converter writes for the same files, and the photo lines up with the
camera's JPEG on the GH5, GH5 Mark II, GH6 and GH7. Adobe's converter leaves the newer bodies
uncorrected, while Bayerz corrects them too. Panasonic files record no vignetting.

**Sony** cameras write a table that says how far to move each ring of the photo, from the centre to
the corner. The picture is then enlarged until no empty edge shows, as the camera does for its JPEG.
There is a table for the vignetting too, but in Sony's RAW files the light has already been evened,
so Bayerz corrects only the distortion.

**Canon** CR2 and CR3 files contain curves for the lens on the camera, made of a few values from the
centre to beyond the corner. They say how much light is left at each distance, and how far out of
place a point is recorded there. Next to them is what the camera did for its own JPEG: which
corrections were on, and how much of each (often the corners are raised by only 70 % of what the
lens lost). Bayerz applies the same corrections by the same amount. If **Distortion correction** was
off in the camera's menu, the photo opens with its distortion, like the camera's JPEG.

Canon doesn't document these numbers, so we worked them out by measuring the cameras' JPEGs. On 15
EOS photos with 15 lenses the two agree within a pixel or two, apart from a zoom of up to 0.3 %. The
oldest bodies (20D to 40D, 350D to 450D, 1000D) record nothing.

The **PowerShot** compacts always correct the lens. From the G16 and S120 on, Bayerz removes nearly
all of their distortion, though a little is left near the corners at the wide end of a few models
(G7 X Mark III, G9 X Mark II, G1 X Mark III). The ones before them
(S95, S100, S110, G1 X) write a shorter curve, and there the photo lines up with the JPEG within 0.1 %.
When one of these cameras left its JPEG uncorrected, as the G11, G12 and the G15 at the long end do,
Bayerz leaves the photo as it is too.

**Nikon** Z cameras write three coefficients and a switch that says whether the camera corrects the lens. A point at distance r from the centre of the corrected picture (1 at the corner) lies at r·(1 + a·r² + b·r³ + c·r⁴) in the recorded one. The result agrees within a pixel with what Adobe's DNG converter writes, on 25 photos with four lenses. The reflex bodies and the 1 series record nothing Bayerz can use, so their photos open uncorrected.

The **Coolpix** from the B700 on (A1000, P950, P1000, P1100) write a curve instead: at seventeen
distances from the centre, by how many hundredths a point is recorded out of place. Against the
cameras' own JPEGs the photo lines up within 0.2 %. The older ones (P330, P7700, P7800) don't write it,
and open uncorrected.

**Fujifilm** RAF files contain two tables with values at nine or more distances from the centre. One
says by how many hundredths a point is recorded too far out, at the place where it is recorded, and
the other how much light is left there. Bayerz fits the curves above to them. On the GFX bodies we
checked the result against the cameras' own JPEGs.

**Samsung** NX cameras, the EX1 and the WB2000 write two coefficients, and what the camera did for its own
JPEG. A point at r pixels from the centre lies at r·(1 + a·r² + b·r⁴) in the recorded picture. On the
NX10, NX300 and NX mini the photo lines up with the camera's JPEG within 0.1 %. The NX1 and NX500
correct their JPEGs too, but we haven't found where they write the numbers, so their photos open
uncorrected.

**Pentax** cameras write some numbers when the correction is on, and we don't know how to read them yet:
we have only one photo taken with it. For now these photos open uncorrected.

**DNG files** (from drones, phones or converters) contain the same corrections as **opcodes**, small
instructions for the program that reads the file. Bayerz carries out these:

- **WarpRectilinear**: the distortion, around the optical centre of the lens, which may not be the
  middle of the crop. Its radial terms become the distortion described above (if the file gives one
  per colour, the green one is used).
- **FixVignetteRadial**: the vignetting, as a curve from that same centre.
- **GainMap** after the demosaic: a grid of gains laid over the photo, one per colour. It evens out
  the light point by point and removes the tint some lenses leave in the corners (on DJI's drones
  the corners are raised up to 2.6 times, blue more than red). The Vignetting switch turns this off
  too.

A DNG can also ask for opcodes before the demosaic, such as bad sites to fill, a phone's gain maps
for each colour site, tables and curves. These aren't lens corrections, and they are always carried
out when the file is read.

**The photo is resampled only once.** The correction is the last step of the first half of the
pipeline, right after the demosaic. Each pixel of the result is read from the demosaiced picture at
the point where the lens put it, and the same step scales the photo to its size on screen. At full
size the reading is sharp (a Catmull-Rom curve, kept within its four nearest pixels so that it never
creates halos). At smaller sizes it averages several points spread over the pixel. A zoomed view
develops as much extra sensor area around it as the correction needs, so it looks the same as that
part of the whole photo.

**The white balance picker** reads the area you point at in the corrected photo, wherever the lens
put it.

On a 20 MP photo the correction takes about 4.4 ms on the graphics card and about 0.2 s on the
processor.

## Where it sits in the pipeline

After the [demosaic](demosaic.md) and the purple fringe, before [white balance](white-balance.md).
Everything that follows, masks included, works on the corrected photo. See [The
pipeline](../how-it-works/pipeline.md).

## From the command line

```sh
bayerz analyze photo.orf            # "distortion: barrel, corners moved 247.0 px …"
                                    # "falloff:    corners raised 1.85 EV …"
bayerz edit photo.orf set lens.distortion=false
bayerz render photo.orf -o photo.jpg --set lens.enabled=false   # both off
```

Bayerz corrects RAW files from Olympus and OM System (ORF), Panasonic (RW2), Sony (ARW, distortion),
Canon (CR2, CR3), Nikon Z and recent Coolpix (NEF, NRW, distortion), Samsung (SRW, distortion) and
Fujifilm (RAF), and DNG files with the opcodes above, including those from DJI's drones. Other cameras record their corrections differently, and
support for them will come.
