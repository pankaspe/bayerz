# Security

Bayerz opens files that may come from anywhere, so a photo that crashes it, keeps it busy forever or gets
out of the isolated reader (`bayerz-decode`) is a bug we want to know about.

Please report it privately, with **Report a vulnerability** in the repository's
[Security tab](https://github.com/pankaspe/bayerz/security/advisories/new). Attach the file if you can, and say
which version you used (`bayerz version`). If a file only fails to open, or looks wrong, an ordinary
[issue](https://github.com/pankaspe/bayerz/issues/new/choose) is the right place.

Bayerz is a pre-alpha made by one person, so fixes go into the next version and older ones are not patched.
How releases are signed and how to check one is in [`docs/release.md`](docs/release.md).
