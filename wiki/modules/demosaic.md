# Demosaic

Turns the sensor's colour mosaic into full colour pixels.

**Key** `demosaic` · runs once · always on · no parameters yet

Each pixel of the sensor records one colour, red, green or blue, through the Bayer filter
over it. The demosaic estimates the two missing colours of every pixel from its neighbours,
following edges so that fine detail stays sharp.

> [!NOTE]
> On very fine, high-contrast detail (distant branches, fabric) a few pixels can show false
> colour: small coloured speckles. A choice of methods and a false-colour cleanup are planned.
