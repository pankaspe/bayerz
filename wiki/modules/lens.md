# Lens

Undoes the lens's distortion and its darker corners, as the camera recorded them in the file:
straight lines, even light, the edges cut as the camera's own JPEG cuts them.

**In the darkroom:** DEVELOP, row **Lens** (Raw) · **Key** `lens` · runs once · on by default ·
no mask

## What it does

Small lenses, the zooms and wide primes of Micro Four Thirds above all, are designed to be
corrected by the camera: the lens bends straight lines a little (a **barrel**, lines bowing
outwards, or a **pincushion**, bowing inwards) and lets the corners fall darker
(**vignetting**). The camera knows its lens, and writes into every RAW file how to undo both.
Its own JPEG is made with those numbers; Bayerz reads the same numbers and does the same.

- **Distortion**: every point of the photo is taken from where the lens drew it. Undoing a
  barrel pulls the corners out, so the camera's picture is cut a little, exactly as much as its
  JPEG is: no empty edges, no stretched ones. On an OM-1 with the 17 mm f/1.8 the corners move
  about 250 px.
- **Vignetting**: the light is raised towards the corners as much as the lens lowered it,
  about 1.9 EV at the corners for the 17 mm at f/1.8. When the camera already evened the light
  itself (its "shading compensation"), the file says so and nothing more is done.

Nothing is guessed: a file that records neither is left as it is, and the row says so.

## When to use it

Leave it on. Turn **Distortion** off for a photo whose curved lines you like (a fisheye look,
an architecture shot you will correct by hand), or to see the whole frame the sensor recorded.
Turn **Vignetting** off when you want the lens's natural falloff, or add a
[vignette](vignette.md) on top for a stronger one.

## Controls

| Control | Key | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| Distortion | `distortion` | on, off | on | Straight lines made straight again, the edges cut as the camera does |
| Vignetting | `vignetting` | on, off | on | The corners' light raised as much as the lens darkened them |

Under the switches, a line says what the file records: both, only one, or nothing.

## How it works

**What the file says.** Olympus and OM System cameras write the distortion as three
coefficients and a scale: a point at distance r from the centre of the corrected picture
(measured in half-diagonals) lies at s·r·(1 + k1(sr)² + k2(sr)⁴ + k3(sr)⁶) in the recorded one.
Bayerz's result was checked against the camera's own JPEGs at 17 mm and 61 mm: the two agree
within half a pixel everywhere. The vignetting is sixteen gains from the centre to the corner;
Bayerz fits a smooth curve to them.

**Panasonic** cameras write the distortion the other way round, in their own terms: a point of
the recorded picture at distance u from the sensor's centre (measured in the sensor's
half-diagonals) lies at scale·u·(1 + a·u² + b·u⁴ + c·u⁶) in the corrected one, with a switch
that says whether to apply it. Bayerz turns that around into the form above when the file is
read (within a tenth of a pixel). The result agrees with what Adobe's DNG converter writes for
the same files within 0.1 px, and the photo lines up with the camera's own JPEG on the GH5, GH5 Mark II, GH6
and GH7: Adobe's converter leaves the newer bodies uncorrected, Bayerz does not. Panasonic
files record no vignetting.

**Sony** cameras write a table: how much each ring of the photo, from the centre to the corner, is moved. The
picture is then enlarged until no empty edge shows, as the camera does for its JPEG. Sony also writes a table for the
vignetting, but its RAW already has that light evened, so only the distortion is undone.

**Canon** CR2 and CR3 files carry, for the lens on the camera, curves of a few values from the centre to beyond the corner:
how much light is left at each distance, and how far off a point is recorded there. Beside them is what the camera did with
its own JPEG: which corrections were on, and how much of each (the corners are often raised by 70 % of what the lens
lost). Bayerz makes the same ones, as much. With **Distortion correction** off in the camera's
menu, the photo opens with its distortion, as the camera's JPEG is. Nobody
documents these numbers: they were worked out by measuring the cameras' JPEGs, and on 15 EOS photos with 15 lenses the
two agree within a pixel or two, but for a zoom of up to 0.3 %. The oldest bodies (20D to 40D, 350D to 450D, 1000D) record nothing.

The **PowerShot** compacts always correct. From the G16 and S120 on, Bayerz undoes nearly all of their distortion; at the
wide end of a few (G7 X Mark III, G9 X Mark II, G1 X Mark III) a little is left near the corners. The older ones (G9 to G15, S95 to S110, SX50) open uncorrected.

**Nikon** Z cameras write three coefficients and a switch that says whether the camera corrects the lens: a point at
distance r from the centre of the corrected picture (1 at the corner) lies at r·(1 + a·r² + b·r³ + c·r⁴) in the recorded
one. The result agrees with what Adobe's DNG converter writes within a pixel on 25 photos with four lenses. The
reflex bodies, the 1 series and the Coolpix record nothing Bayerz can use: their photos open uncorrected.

**Fujifilm** RAF files carry two tables of values at nine or more distances from the centre: by how many hundredths a point is
recorded farther out than it should be, at the place where it is recorded, and how much light is left there. Bayerz fits the curves
above to them. On the GFX bodies the result was checked against the cameras' own JPEGs.

**Pentax** and **Samsung** files: Bayerz does not read what they say of the lens. Their photos open uncorrected.

**DNG files** (drones, phones, files from a converter) carry the same corrections as
**opcodes**, small instructions the file asks a reader to carry out. Bayerz makes these:

- **WarpRectilinear**: the distortion, around the lens's optical centre, which need not be the
  middle of the crop. Its radial terms become the distortion above (for a file that gives one
  per colour, the green one's).
- **FixVignetteRadial**: the vignetting as a curve from that centre.
- **GainMap** after the demosaic: a grid of gains laid over the photo, one per colour, that
  evens the light point by point and takes out the tint some lenses leave in the corners
  (DJI's drones raise their corners up to 2.6 times, the blue more than the red). The
  Vignetting switch turns it off with the rest.

The opcodes a DNG asks for before the demosaic (bad sites to fill, a phone's gain maps per
colour site, tables and curves) are not lens corrections: they are always made, when the file
is read.

**One resampling.** The correction is the last step of the first half of the pipeline, right
after the demosaic: each pixel of the result is read from the demosaiced picture where the
lens put it, and the same step also scales it to the size on screen, so the photo is resampled
only once. At full size the reading is sharp (a Catmull-Rom curve, kept within its four
nearest pixels so it never rings); smaller, it averages several points spread over the pixel.
A zoomed view develops as much more of the sensor around it as the warp needs, so it is the
same as the same place in the whole photo.

**The white balance picker** reads the area you point at in the corrected photo, where the
lens put it.

On the graphics card it costs about 4.4 ms on a 20 MP photo; on the processor about 0.2 s.

## Where it sits in the pipeline

After the [demosaic](demosaic.md) and its purple fringe, before
[white balance](white-balance.md). Everything after it, masks included, works on the corrected
photo. See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```sh
bayerz analyze photo.orf            # "distortion: barrel, corners moved 247.0 px …"
                                    # "falloff:    corners raised 1.85 EV …"
bayerz edit photo.orf set lens.distortion=false
bayerz render photo.orf -o photo.jpg --set lens.enabled=false   # both off
```

Supported today: Olympus and OM System (ORF), Panasonic (RW2), Sony (ARW, distortion), Canon (CR2, CR3), Nikon Z (NEF, distortion) and Fujifilm (RAF) RAW files, and DNG files that carry the opcodes
above (DJI's drones among them). Other cameras' files record their corrections differently;
they will come.
