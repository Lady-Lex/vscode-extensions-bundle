# VS Code VSIX Offline Bundle

This bundle uses one metadata file plus reusable scripts. Continue is intentionally excluded.

## Files

- `metadata/microsate-20260703.json`: extension metadata. Edit this to maintain the list.
- `download-vsix.py`: recommended cross-platform downloader for Windows / Linux / macOS, requires Python 3.
- `download-vsix.ps1`: Windows PowerShell downloader; also works in PowerShell 7 on Linux/macOS.
- `download-vsix-win.ps1`: same as `download-vsix.ps1`, kept as a clearly named Windows entry.
- `download-vsix-unix.sh`: Bash downloader for Linux/macOS, requires `bash`, `curl`, and `python3`.
- `download-vsix-linux.sh`: Linux-named copy of the Unix downloader.
- `download-vsix-macos.sh`: macOS-named copy of the Unix downloader.
- `install-vsix.ps1`: Windows VS Code offline installer.

## Recommended universal download method

Run on an internet-connected machine:

```bash
python3 ./download-vsix.py
```

On Windows, depending on how Python is installed:

```powershell
py .\download-vsix.py
```

Downloaded files go to `./vsix` by default.

## Windows download method

```powershell
powershell -ExecutionPolicy Bypass -File .\download-vsix.ps1
```

or with PowerShell 7:

```powershell
pwsh .\download-vsix.ps1
```

## Linux download method

```bash
chmod +x ./download-vsix-linux.sh
./download-vsix-linux.sh
```

## macOS download method

```bash
chmod +x ./download-vsix-macos.sh
./download-vsix-macos.sh
```

## Install on an offline/intranet Windows machine

Copy the whole folder, including `metadata/microsate-20260703.json`, `install-vsix.ps1`, and the `vsix` directory, then run:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-vsix.ps1 -Force
```

## Target platform note

`metadata/microsate-20260703.json` is currently configured for a Windows x64 target machine. In particular, `ms-vscode.cpptools` uses:

```json
"targetPlatform": "win32-x64"
```

That means even if you run the downloader on Linux/macOS, it still downloads the Windows x64 C/C++ large VSIX package, which is usually what you want when preparing packages for a Windows intranet machine.

To prepare packages for a different target, either edit the metadata or pass an override for platform-specific items:

```bash
python3 ./download-vsix.py --target-platform linux-x64 --out-dir ./vsix-linux-x64
python3 ./download-vsix.py --target-platform darwin-arm64 --out-dir ./vsix-darwin-arm64
```

Common target values include `win32-x64`, `win32-arm64`, `linux-x64`, `linux-arm64`, `darwin-x64`, and `darwin-arm64`.

## Maintenance

- Disable an extension: set `"enabled": false`.
- Pin a version: change `"version": "latest"` to a concrete version string, for example `"1.30.5"`.
- Change platform-specific VSIX: edit `"targetPlatform"`.
- Add a new extension: copy one object in `extensions` and change `id`, `publisher`, `extension`, and `fileName`.

`ms-vscode.cpptools` is configured as a Windows x64 platform-specific package, so it downloads the larger offline-friendly package.
