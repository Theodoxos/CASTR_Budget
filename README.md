# CASTR Budget

A local Windows budgeting app. The Flutter UI talks to a Rust server that stores one SQLite file.

## Run from this repo

From the repository root:

```
cargo build -p server
```

From `apps/app`:

```
flutter run -d windows
```

Or `scripts/run-desktop.ps1`. The app starts `server.exe` when nothing is already listening on `http://127.0.0.1:8787`. In this tree the database is `data/budget.db`. A packaged install uses `%APPDATA%\CASTR_Budget`.

Windows plugin builds need Developer Mode so Flutter can create symlinks (`start ms-settings:developers`).

## Installer

```
powershell -ExecutionPolicy Bypass -File scripts\package-windows.ps1
```

Requires [Inno Setup 6](https://jrsoftware.org/isinfo.php) (`winget install JRSoftware.InnoSetup`). Output: `dist\CASTR_Budget_Setup_1.0.0.exe`. The wizard asks for the install folder and an optional desktop shortcut.

## Server settings

| Variable | Default | Purpose |
| --- | --- | --- |
| `BUDGET_BIND` | `127.0.0.1` | Address the server listens on |
| `BUDGET_PORT` | `8787` | Port |
| `BUDGET_DATA_DIR` | `data` | Directory that contains `budget.db` |
| `BUDGET_PASSWORD` | empty | Required when the bind address is not localhost |
| `BUDGET_WEB_DIR` | empty | Folder of the Flutter web build to serve |

`GET /health` returns `{"status":"ok"}` and does not require the password. Other routes do, when a password is set (`Authorization: Bearer <password>`).

## Docker

```
docker compose up --build
```

Publishes port 8787 and stores the database in the `budget-data` volume. Set `BUDGET_PASSWORD` in the environment first.
