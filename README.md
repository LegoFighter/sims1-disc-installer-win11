# The Sims (2000) disc installer for Windows 10/11

A small PowerShell script that gets the installer of the **original The Sims CD** running on 64-bit Windows 10 and 11.

It contains no game files and no crack. You need your own original disc and its serial number.

> 🇩🇪 Kurzfassung: Original-CD einlegen, `Install-Sims1.cmd` doppelklicken, Seriennummer eingeben. Das Skript umgeht nur die Probleme des Installers – das Spiel selbst startet wegen des SafeDisc-Kopierschutzes unter Windows 10/11 trotzdem nicht ohne Weiteres (siehe [After the installation](#after-the-installation)).

## Usage

1. Insert the disc.
2. Download this repository (Code → Download ZIP) and unpack it.
3. Double-click `Install-Sims1.cmd`.
4. Enter your serial number in the setup window and follow the wizard.

From a PowerShell prompt you can also run it directly:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-Sims1.ps1
```

| Parameter | Meaning |
| --- | --- |
| `-Drive D` | Drive letter of the disc. Detected automatically if omitted. |
| `-Language German` | Folder below `Setup\` to install from. Only needed on multi-language discs. |
| `-LauncherArgument 10` | Number passed to the setup. Defaults to `SKU` from `MAXIS.INI` on the disc. |
| `-KillBlockers` | End a process that blocks the setup without asking first. |

## What goes wrong without it

| Symptom | Cause | What the script does |
| --- | --- | --- |
| `Setup.exe` on the disc starts and nothing ever appears | The launcher calls `Setup\<Language>\_s327.exe`, a **16-bit** InstallShield 5 stub. 64-bit Windows cannot run 16-bit programs. | Runs the stub through [otvdm / winevdm](https://github.com/otya128/winevdm), an open-source 16-bit emulator. |
| "Please use the launcher to install." | The setup script exits unless it gets the number the disc launcher normally passes. | Passes the `SKU` value from `MAXIS.INI`. |
| The setup splash disappears and nothing happens, `_INSxxxx._MP` sits in Task Manager | The InstallShield engine sends a window message to every program and waits. One program that never answers freezes it forever. | Uses Windows' wait chain analysis to find that program and offers to end it. |

otvdm v0.9.0 is downloaded from its official GitHub release on first use, checked against a pinned SHA-256, and unpacked to `%LOCALAPPDATA%\Sims1DiscInstaller`. Nothing is installed system-wide; delete that folder to remove it.

## Tested with

- The Sims, German retail CD from 2000 (volume label `The Sims`, `SKU=10`), Windows 11 Home build 26300.
- The blocking program on the test machine was Intel's `EnduranceGamingProcess.exe`. It comes back after a reboot.

Other language versions and the expansion pack discs are untested. Reports are welcome.

## After the installation

The installer finishing does not mean the game starts. The original `Sims.exe` is protected by **SafeDisc**, and Windows 10/11 no longer load its driver (`secdrv.sys`). This script does not change that.

Legitimate ways to play today:

- **The Sims Legacy Collection** (EA app / Steam) is the official re-release for Windows 10/11.
- For widescreen and high resolutions on the classic game, see FaithBeam's [Sims 1 Widescreen Patcher](https://github.com/FaithBeam/ps-sims-widescreen-fixer).

## Troubleshooting

- **No setup window after two minutes** – open Task Manager → Details, right-click `_INSxxxx._MP` → *Analyze wait chain*. End the process listed there, or rerun the script from an elevated PowerShell with `-KillBlockers`.
- **"Could not end …"** – the blocking program runs with higher rights. Start PowerShell as administrator and run the script again.
- **Several languages on the disc** – pass `-Language <folder name>`.
- **Checksum error for otvdm** – the download was incomplete or changed. Nothing was executed; run the script again.

## License

MIT, see [LICENSE](LICENSE). otvdm/winevdm is a separate project under its own license. The Sims is a trademark of Electronic Arts; this project is not affiliated with EA or Maxis.
