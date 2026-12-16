# Pixel Rumble — Alpha 0.1

Juego iOS de pelea en plataformas estilo Smash Bros., pixel art ultra
pixelado, landscape. Arena La Ceiba: Caona y Kukú contra El Quebrantador
(likeness de Borikén, arreglo A guerrero de raíces aprobado por William
el 2026-12-16). Especificación completa en `ALPHA-0.1.md`.

- Versión 0.1.0 build 1, bundle `com.vankonig.pixelrumble`, iOS 16+.
- Swift + SpriteKit, proyecto XcodeGen (`project.yml`).
- Modos: Versus CPU (3 dificultades) y Versus local 2 jugadores con
  controles táctiles divididos. Regla: 3 vidas o 2 minutos.
- Movesets completos de ambos, escudo/esquiva/agarre/doble salto,
  ultimate con barra, español/inglés, sonidos sintetizados.
- Fuera del Alpha: online, controller support, más personajes/arenas.

## Build (CI)

El workflow `workflow-build-ipa.yml.txt` (copia en
`.github/workflows/build-ipa.yml`) compila un IPA sin firmar en macOS,
corre el smoke test en simulador (`tools/smoke-test.sh`, lanza la app,
entra a pelea vs CPU, ejercita controles/pausa/reanudar) y publica el
IPA en `ci-output/` en chunks base64 con `build-status.txt`
(tamaño y SHA-256 incluidos).

Reconstruir: `cat ci-output/ipa-chunk-*.b64 | base64 -d > PixelRumble.ipa`

## Estado 2026-12-16

Código completo y auditado localmente. Bloqueador: el conector de
GitHub no puede crear el repo privado `Vankonig/pixel-rumble`
(403 "Resource not accessible by integration" al crear repositorios).
Para desbloquear: William crea el repo privado `pixel-rumble` en
github.com, lo añade a la GitHub App de Muse (Settings → Connectors →
GitHub → seleccionar repos), y añade el workflow
`.github/workflows/build-ipa.yml` desde la web de GitHub si el
conector no puede escribir en `.github/workflows/` (pasó igual con
Cluck or Die). Con eso se sube el código y el CI produce el IPA.
