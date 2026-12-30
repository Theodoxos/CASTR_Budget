# CASTR_Budget

A local budgeting app. The Flutter client talks to a Rust server. The server owns one SQLite file.

The product rules are in [documents/requirements.md](documents/requirements.md). The phase plan is in [documents/implementation-plan.md](documents/implementation-plan.md).

## Run on this machine

From the repository root, build the server once, then start the Windows app from `apps/app`:

```
cargo build -p server
```

```
flutter run -d windows
```

The app starts `server.exe` itself when nothing is already listening on `http://127.0.0.1:8787`. In this source tree it uses `data/budget.db`. A packaged copy of `CASTR_Budget.exe` with `server.exe` beside it uses `%APPDATA%\CASTR_Budget`. If you already have `cargo run -p server` in another terminal, the app uses that process instead of starting a second one.

On Windows, plugin builds need Developer Mode so Flutter can create symlinks (`start ms-settings:developers`). The same UI is also served by the server after `flutter build web` when `BUDGET_WEB_DIR` points at `apps/app/build/web`.

The first start creates the tables in the database file. If the file is missing, the server creates it.

`scripts/run-desktop.ps1` builds the server and runs the Windows app. `scripts/run-desktop.sh` still starts the server, then the Linux or macOS app, with data under `~/.local/share/CASTR_Budget`.

To build a folder you can zip and run without Rust or Flutter:

```
cargo build -p server --release
flutter build windows
```

`server.exe` is copied next to `CASTR_Budget.exe` in `apps/app/build/windows/x64/runner/Release`.

## Windows installer

The installer lets the user pick the install folder and whether to add a desktop shortcut. Start Menu entry is always created. Budget data stays in `%APPDATA%\CASTR_Budget`, not the install folder.

Install [Inno Setup 6](https://jrsoftware.org/isinfo.php) (`winget install JRSoftware.InnoSetup`), then from the repository root:

```
powershell -File scripts\package-windows.ps1
```

That builds the release server and app, then writes `dist\CASTR_Budget_Setup_1.0.0.exe`.

## Server settings

| Variable | Default | Purpose |
| --- | --- | --- |
| `BUDGET_BIND` | `127.0.0.1` | Address the server listens on |
| `BUDGET_PORT` | `8787` | Port |
| `BUDGET_DATA_DIR` | `data` | Directory that contains `budget.db` |
| `BUDGET_PASSWORD` | empty | Required when the bind address is not localhost |
| `BUDGET_WEB_DIR` | empty | Folder of the Flutter web build to serve |
| `ASSISTANT_PYTHON` | `python` | Interpreter for the chat sidecar |
| `ASSISTANT_SCRIPT` | `apps/assistant/assistant.py` | Sidecar script |
| `LLM_BASE_URL` | `http://127.0.0.1:11434/v1` | OpenAI-compatible chat API, including Ollama |
| `LLM_MODEL` | `llama3.2` | Model name |
| `LLM_API_KEY` | empty | Key for a hosted model |

`GET /health` returns `{"status":"ok"}` and does not require the password. Every other route does, when a password is set. Send it as `Authorization: Bearer <password>`.

## Chat sidecar

From the repository root:

```
python -m venv .venv
.venv\Scripts\python -m pip install -r apps\assistant\requirements.txt
```

The server starts the sidecar on `127.0.0.1:8790` when a chat message arrives. The sidecar calls read-only tool routes. It does not open the database. If Python or the model is unavailable, budgeting still works and chat reports that the assistant is unavailable.

## Docker

Set a password, then:

```
docker compose up --build
```

The compose file publishes port 8787 and stores the database in the `budget-data` volume. Open `http://127.0.0.1:8787` and enter that password in the app.
