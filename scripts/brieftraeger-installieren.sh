#!/usr/bin/env bash
# Richtet den Dienst "brieftraeger" fuer den angemeldeten Benutzer ein (Debian 13).
# Aufruf: brieftraeger-installieren.sh <Pfad zum Programm brieftraeger>
# Legt nur Dateien unter ~/.local, ~/.config und ~/.cache an. Startet nichts.
set -euo pipefail

PROGRAMM="${1:?Aufruf: $0 <Pfad zum Programm brieftraeger>}"
WHISPER_VERSION=v1.9.6
WHISPER_COMMIT=96ec4d9823e9d0211944172da35f9f29134af990
MODELL=ggml-large-v3-turbo-q5_0.bin
MODELL_SHA256=394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2

ZIEL="$HOME/.local/lib/simul-brieftraeger"
KONFIG="$HOME/.config/simul-brieftraeger"
BAU="$HOME/.cache/simul-brieftraeger"
DIENST="$HOME/.config/systemd/user/simul-brieftraeger.service"

for befehl in git cmake c++ curl ffmpeg sha256sum systemctl; do
  command -v "$befehl" >/dev/null || { echo "Es fehlt: $befehl" >&2; exit 1; }
done
mkdir -p "$ZIEL" "$BAU" "$(dirname "$DIENST")"
mkdir -p -m 700 "$KONFIG"

install -m 755 "$PROGRAMM" "$ZIEL/brieftraeger"

if [ ! -x "$ZIEL/whisper-cli" ]; then
  [ -d "$BAU/whisper.cpp" ] || git clone -q --depth 1 --branch "$WHISPER_VERSION" \
    https://github.com/ggml-org/whisper.cpp "$BAU/whisper.cpp"
  [ "$(git -C "$BAU/whisper.cpp" rev-parse HEAD)" = "$WHISPER_COMMIT" ] || {
    echo "whisper.cpp hat nicht den erwarteten Stand" >&2; exit 1; }
  cmake -S "$BAU/whisper.cpp" -B "$BAU/whisper.cpp/build" -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF -DWHISPER_BUILD_TESTS=OFF >/dev/null
  cmake --build "$BAU/whisper.cpp/build" -j"$(nproc)" --target whisper-cli >/dev/null
  install -m 755 "$BAU/whisper.cpp/build/bin/whisper-cli" "$ZIEL/whisper-cli"
fi

if ! echo "$MODELL_SHA256  $ZIEL/$MODELL" | sha256sum -c --status 2>/dev/null; then
  curl -fL --progress-bar -o "$ZIEL/$MODELL.neu" \
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$MODELL"
  echo "$MODELL_SHA256  $ZIEL/$MODELL.neu" | sha256sum -c --status || {
    echo "Das Sprachmodell hat eine falsche Pruefsumme" >&2; exit 1; }
  mv "$ZIEL/$MODELL.neu" "$ZIEL/$MODELL"
fi

# Vorhandene Zugangsdaten bleiben unberuehrt.
if [ ! -e "$KONFIG/env" ]; then
  (umask 077; cat > "$KONFIG/env" <<ENV
RUECKFRAGE_BENUTZER=
RUECKFRAGE_PASSWORT=
RUECKFRAGE_SCHLUESSEL=
RUECKFRAGE_EMPFAENGER=
BRIEFTRAEGER_URL=
BRIEFTRAEGER_TOKEN=
ENV
  )
fi

cat > "$DIENST" <<UNIT
[Unit]
Description=Reicht Matrix-Nachrichten an Claude weiter
StartLimitIntervalSec=0

[Service]
EnvironmentFile=%h/.config/simul-brieftraeger/env
Environment=BRIEFTRAEGER_ORDNER=%S/simul-brieftraeger
Environment=BRIEFTRAEGER_WHISPER=%h/.local/lib/simul-brieftraeger/whisper-cli
Environment=BRIEFTRAEGER_MODELL=%h/.local/lib/simul-brieftraeger/$MODELL
StateDirectory=simul-brieftraeger
StateDirectoryMode=0700
ExecStart=%h/.local/lib/simul-brieftraeger/brieftraeger
Restart=always
RestartSec=60
NoNewPrivileges=yes

[Install]
WantedBy=default.target
UNIT

echo "Installiert. Als Naechstes die Werte eintragen: $KONFIG/env"
