# Pixel Rumble — Alpha 0.2

Aprobado por William el 2026-12-16: gráficos como la imagen arreglo A y
animación fluida de brazos y piernas en cada golpe, paso y salto.

## Gráficos y animación
- Pixel art detallado ultra estilo arreglo A para los 4 luchadores y las
  2 arenas. Nada de los sprites simples del Alpha 0.1.
- Cada luchador tiene hoja de sprites de 9 frames: idle, correr x2,
  salto, caída, aterrizaje, anticipación (windup), golpe (strike) y daño.
  Ciclo de correr con frame intermedio, respiración en idle, squash al
  aterrizar, inclinación y estirón con easing en golpes y saltos.
- Kukú visible en el hombro de Caona aleteando y como proyectil.
- Pollo corre con patas, aletea al saltar y planea manteniendo salto.
- Arte embebido en base64 en `PixelRumble/ArtData.swift` (viaja como
  texto; el workflow no se tocó). Hojas originales en `art02/`.

## Contenido
- 4 luchadores jugables desde selección + 2 siluetas "?":
  Caona y Kukú, El Quebrantador, Pollo (escopeta, rifle, huevo granada
  cargable/picante, aleteo/planeo, ultimate Minigun de Maíz) y Segis
  (burbujas moradas, recordatorio teledirigido, teletransporte de chat,
  modo silencio con contraataque, ultimate Resumen de las 6 a.m.).
- 2 arenas con selector en versus: La Ceiba y The Farm House NOCTURNA
  como la granja de Cluck or Die (cielo azul oscuro/morado con luna y
  estrellas, granero rojo oscuro con faroles encendidos, casa con
  ventanas cálidas, pacas de heno como plataformas, cerca, tractor,
  pozo, luciérnagas, gallinas de fondo que se espantan con ultimates,
  tema country). Fondo: art02/arena-farm-night.png.
- Todo lo del 0.1 sigue: VS CPU 3 dificultades (IA para los 4, Pollo CPU
  mantiene distancia), VS local 2P, %/ring-out, 3 vidas o 2 minutos,
  escudo/esquiva/agarre/doble salto, ultimates, pausa que reanuda, ES/EN.
- Versión 0.2.0 build 2, landscape, bundle com.vankonig.pixelrumble.
