# Project NOMAD — Full Offline External Drive Installer

Create a complete, **100% offline** installer for [Project NOMAD](https://www.projectnomad.us/) on an external hard drive — built for **novices**, with **one command** to download and **one click** to install.

No Docker, Python, or Git is required on the Windows PC you use to download the bundle.

---

## One-Command Download (Windows 10 / 11)

1. Plug in your external hard drive.
2. **Open Windows PowerShell** (pick whichever method is easiest):
   - **Easiest (Keyboard):** Press **`Win + R`** on your keyboard (hold the Windows key and tap `R`), type `powershell`, and press **Enter**.
   - **Or via Start Menu:** Click the **Start** button (Windows icon at the bottom), type **`PowerShell`**, and click **Windows PowerShell**.
   - **Or via Desktop/Folder:** Hold **`Shift`** + right-click any empty space on your Desktop, then click **Open PowerShell window here** (or **Open in Terminal** on Windows 11).
3. Copy and paste this single command into the PowerShell window (right-click inside the window to paste) and press **Enter**:

```powershell
irm "https://raw.githubusercontent.com/etreby/project-nomad-offline/main/download.ps1?v=5" | iex
```

It will:
- **Ask you where to save** (opens a folder picker showing your external drives).
- Automatically download **ALL operating system installers** (Windows, macOS Apple Silicon & Intel, Linux Ubuntu/Debian `.deb`s).
- Automatically download **ALL 23 Docker container images** for both `amd64` and `arm64` (Command Center + all 17 Supply Depot apps: Kiwix, Ollama, Qdrant, Kolibri, CyberChef, FlatNotes, Jellyfin, Calibre-Web, Stirling-PDF, Vaultwarden, and more).
- Automatically download **ALL offline resources** (all Wikipedia & Kiwix category `.zim` libraries + all offline ProtoMaps `.pmtiles`).
- Automatically download **Project NOMAD's default Ollama AI models** (`llama3.1:8b-text-q4_1`, `deepseek-r1:1.5b`, `llama3.2:1b-text-q2_K`, `nomic-embed-text:v1.5`).
- Auto-resume & auto-retry: interrupted downloads resume from the exact byte, and failed transfers retry automatically.

### One-Command Download (Linux / macOS)

```bash
curl -fsSL https://raw.githubusercontent.com/etreby/project-nomad-offline/main/download.sh | bash
```

---

## How the Novice Installs It Offline

Once the download finishes, plug the external hard drive into **any offline computer** and:

- **Windows 10 / 11:** Double-click **`INSTALL-WINDOWS.bat`**
- **macOS (Apple Silicon & Intel):** Double-click **`INSTALL-MAC.command`**
- **Linux (Ubuntu / Debian):** Run **`sudo bash INSTALL-LINUX.sh`**
- Or open **`START-HERE.html`** in any browser on the drive for visual step-by-step instructions.

When installation finishes, Project NOMAD opens automatically at `http://localhost:8080`.
