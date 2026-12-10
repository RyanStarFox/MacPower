MacPower reads iPhone and Apple Watch battery through a small helper process.
The helper is dynamically linked to the libraries below. Their object code is
shipped as separate dylibs under Contents/Frameworks/MobileBattery, not folded
into the MacPower executable. Each library stays under its own license.

- libimobiledevice 1.4.0 — LGPL-2.1-or-later — https://github.com/libimobiledevice/libimobiledevice
- libimobiledevice-glue 1.3.3 — LGPL-2.1-or-later — https://github.com/libimobiledevice/libimobiledevice-glue
- libusbmuxd 2.1.1 — LGPL-2.1-or-later — https://github.com/libimobiledevice/libusbmuxd
- libplist 2.8.1 — LGPL-2.1-or-later — https://github.com/libimobiledevice/libplist
- OpenSSL — Apache-2.0 — https://www.openssl.org/

The license texts next to this notice are the upstream copies.
