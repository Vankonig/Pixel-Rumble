#!/bin/bash
# Smoke test Pixel Rumble (solo CI): compila para simulador, instala,
# lanza con --pixel-smoke (entra directo a pelea vs CPU, ejercita
# controles, especiales, pausa y reanudar) y exige los marcadores
# PIXEL_SMOKE. Compilar no basta: la app tiene que abrir y pelear.
if [ "$PIXEL_SMOKE_INNER" = "1" ]; then exit 0; fi
if [ "$PLATFORM_NAME" != "iphoneos" ]; then exit 0; fi
if [ "$PIXEL_SMOKE" = "0" ]; then echo "SMOKE: desactivado"; exit 0; fi

cd "$SRCROOT" || exit 1
echo "===== SMOKE TEST PIXEL RUMBLE ====="
xcodebuild -version | head -2

python3 - <<'PY'
import json, os, subprocess, sys, time, glob

def run(cmd, timeout=600):
    return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)

out = run(["xcrun", "simctl", "list", "devices", "available", "-j"])
try:
    devices = json.loads(out.stdout)["devices"]
except Exception:
    print("SMOKE FALLO: simctl no devolvio dispositivos")
    print(out.stdout[-1500:], out.stderr[-1500:])
    sys.exit(1)
candidates = []
for runtime, devs in devices.items():
    if "iOS" not in runtime:
        continue
    for d in devs:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            candidates.append((runtime, d["name"], d["udid"]))
if not candidates:
    print("SMOKE FALLO: no hay simulador de iPhone disponible")
    sys.exit(1)
candidates.sort(reverse=True)
runtime, name, udid = candidates[0]
print(f"SMOKE: simulador {name} ({runtime}) {udid}")

print("SMOKE: compilando para simulador...")
build = run([
    "xcodebuild", "-project", "PixelRumble.xcodeproj", "-scheme", "PixelRumble",
    "-configuration", "Release", "-destination", f"id={udid}",
    "-derivedDataPath", "build-sim",
    "PIXEL_SMOKE_INNER=1", "CODE_SIGNING_ALLOWED=YES",
    "CODE_SIGNING_REQUIRED=NO", "CODE_SIGN_IDENTITY=-", "DEVELOPMENT_TEAM=",
    "build",
], timeout=1200)
if build.returncode != 0:
    print("SMOKE FALLO: el build de simulador no compilo")
    print((build.stdout + build.stderr)[-6000:])
    sys.exit(1)
app = "build-sim/Build/Products/Release-iphonesimulator/PixelRumble.app"
if not os.path.isdir(app):
    found = glob.glob("build-sim/Build/Products/*/*.app")
    print("SMOKE: apps encontradas", found)
    if not found:
        sys.exit(1)
    app = found[0]
print("SMOKE: app", app)
# Icono dentro del paquete del simulador (misma ruta de assets que el IPA).
icons = glob.glob(os.path.join(app, "AppIcon*.png")) + \
        glob.glob(os.path.join(app, "Assets.car"))
print("SMOKE: icono/assets en app:", icons)

run(["xcrun", "simctl", "boot", udid], timeout=180)
boot = run(["xcrun", "simctl", "bootstatus", udid, "-b"], timeout=420)
print("SMOKE: bootstatus rc", boot.returncode)
inst = run(["xcrun", "simctl", "install", udid, app], timeout=300)
if inst.returncode != 0:
    print("SMOKE FALLO: no se pudo instalar")
    print(inst.stdout[-2000:], inst.stderr[-2000:])
    sys.exit(1)

bundle = "com.vankonig.pixelrumble"
# Marcadores en archivo dentro del contenedor: la consola de simctl salio
# vacia en el run #3 aunque la app estaba viva. El archivo es la via robusta.
container = run(["xcrun", "simctl", "get_app_container", udid, bundle, "data"], timeout=60)
container_path = container.stdout.strip()
smoke_log = os.path.join(container_path, "Documents", "pixel-smoke.log") if container_path else ""
print("SMOKE: contenedor", container_path or "(sin contenedor)")
if smoke_log:
    try:
        os.makedirs(os.path.dirname(smoke_log), exist_ok=True)
        if os.path.exists(smoke_log):
            os.remove(smoke_log)
    except Exception as e:
        print("SMOKE: no se pudo limpiar el log previo:", e)
run(["xcrun", "simctl", "terminate", udid, bundle], timeout=20)
print("SMOKE: lanzando la app...")
started = time.time()
proc = subprocess.Popen(
    ["xcrun", "simctl", "launch", "--console-pty", udid, bundle, "--pixel-smoke"],
    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
crashed = False
console = ""
required_early = ["PIXEL_SMOKE menu ok", "PIXEL_SMOKE pelea ok",
                  "PIXEL_SMOKE controles ok", "PIXEL_SMOKE pausa ok",
                  "PIXEL_SMOKE reanudar ok"]
file_text = ""
while time.time() - started < 45:
    if proc.poll() is not None:
        crashed = True
        print(f"SMOKE: la app SALIO sola a los {time.time()-started:.1f} s (rc {proc.returncode})")
        break
    if smoke_log and os.path.exists(smoke_log):
        try:
            file_text = open(smoke_log, errors="replace").read()
        except Exception:
            pass
        if all(m in file_text for m in required_early):
            print(f"SMOKE: marcadores completos en archivo a los {time.time()-started:.1f} s")
            break
    time.sleep(0.5)
else:
    print("SMOKE: la app seguia viva a los 45 s")
if smoke_log and os.path.exists(smoke_log):
    try:
        file_text = open(smoke_log, errors="replace").read()
    except Exception as e:
        print("SMOKE: no se pudo leer el log del contenedor:", e)
print("----- LOG DEL CONTENEDOR -----")
print(file_text or "(sin log en contenedor)")
print("----- FIN LOG DEL CONTENEDOR -----")
if proc.poll() is None:
    proc.kill()
try:
    console, _ = proc.communicate(timeout=10)
except Exception:
    console = console or ""
console = (console or "") + "\n" + (file_text or "")

print("----- CONSOLA DE LA APP -----")
print((console or "(sin salida)")[-5000:])
print("----- FIN CONSOLA -----")

markers = [l for l in (console or "").splitlines() if "PIXEL_SMOKE" in l]
print("----- MARCADORES -----")
print("\n".join(markers) if markers else "(sin marcadores PIXEL_SMOKE)")
required = ["PIXEL_SMOKE menu ok", "PIXEL_SMOKE pelea ok",
            "PIXEL_SMOKE controles ok", "PIXEL_SMOKE pausa ok",
            "PIXEL_SMOKE reanudar ok"]
missing = [m for m in required if not any(m in l for l in markers)]
fallos = [l for l in markers if "FALLO" in l]
for m in missing:
    print(f"SMOKE FALLO: falta el marcador '{m}'")
for l in fallos:
    print(f"SMOKE FALLO: {l}")

try:
    os.makedirs("ci-output", exist_ok=True)
    with open("ci-output/pixel-smoke.txt", "w") as f:
        f.write(f"smoke test Pixel Rumble Alpha 0.1: simulador {name} ({runtime})\n")
        f.write("\n".join(markers) if markers else "(sin marcadores)")
        f.write("\n")
except Exception as e:
    print("SMOKE: no se pudo escribir ci-output/pixel-smoke.txt:", e)

reports = sorted(
    glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/PixelRumble*")),
    key=os.path.getmtime, reverse=True)
recent = [r for r in reports if time.time() - os.path.getmtime(r) < 900]
if recent:
    crashed = True
    for r in recent[:2]:
        print(f"----- CRASH REPORT {r} -----")
        try:
            print(open(r, errors="replace").read()[:9000])
        except Exception as e:
            print("no se pudo leer:", e)
        print("----- FIN CRASH REPORT -----")

if missing or fallos:
    print("SMOKE RESULTADO: FALLO (marcadores, ver arriba)")
    sys.exit(1)
if crashed:
    print("SMOKE RESULTADO: CRASH EN EL ARRANQUE")
    sys.exit(1)

# Chequeo final solo informativo: los marcadores PIXEL_SMOKE ya probaron
# que la app arranca, pelea, pausa y reanuda, y que seguia viva a los 45 s.
# En el run #2 (2026-12-16) "simctl spawn launchctl list" se colgo 60 s y
# tumbo un build bueno, asi que este chequeo nunca debe fallar el smoke.
try:
    alive = run(["xcrun", "simctl", "spawn", udid, "launchctl", "list"], timeout=20)
    line = [l for l in alive.stdout.splitlines() if bundle in l]
    print("SMOKE: launchctl ->", line)
except Exception as e:
    print("SMOKE: launchctl no respondio (informativo, no falla):", e)
try:
    run(["xcrun", "simctl", "terminate", udid, bundle], timeout=20)
except Exception as e:
    print("SMOKE: terminate no respondio (informativo, no falla):", e)
print("SMOKE RESULTADO: OK, la app arranca, pelea, pausa y reanuda")
PY
