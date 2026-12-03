# AirDrop-like-thing-for-Windows
Uses an iPhone shortcut to transfer or receive files from a shared folder on Windows. Has some built-in "tutorials". Uses PowerShell so Windows Defender doesn't convulse. Mostly written by Gemini.  
Also includes an optional **AirPlay module** (`AirPlayReceiver`) that can be downloaded from the `?` menu to stream video, music, and screen mirroring from your iPhone.  
You can also use file transfers on Android by installing [Shortcuts.apk](https://github.com/brandown02/AirDrop-like-thing-for-Windows/raw/main/Shortcuts.apk).

Open PowerShell as admin and paste this:
```powershell
irm is.gd/AirDrop_Thing | iex
```

<img src="Demo.gif" width="100%">

## Credits & Licenses
The optional **AirPlay module** (`AirPlayReceiver`) is licensed under the **GNU General Public License v3.0 (GPL-3.0)** and is built using the following open-source projects:

* **[UxPlay](https://github.com/FDH2/UxPlay)** — AirPlay server implementation (GPL-3.0, with components under LGPL-2.1 / MIT / BSD, including [llhttp](https://github.com/nodejs/llhttp)).
* **[FFmpeg](https://ffmpeg.org/)** — Audio and video decoding/demuxing (LGPL-2.1+ / GPL-2.0+).
* **[OpenSSL](https://www.openssl.org/)** — Cryptography and TLS (Apache License 2.0).
* **[libplist](https://github.com/libimobiledevice/libplist)** — Apple property list parsing (LGPL-2.1+).

Source code for `AirPlayReceiver` is available in the [`AirPlayReceiver/`](./AirPlayReceiver) folder.
