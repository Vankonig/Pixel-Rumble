# Pixel Rumble — Alpha 0.3

Lanzado por William el 2026-12-16 tras probar el 0.2: más fluidez,
combos, sonido, menús nuevos, arenas acordes a los personajes, y todo
el paquete 0.3 hablado. Versión 0.3.0 build 3.

## Fluidez y combos
- Crossfade entre poses + easing corporal continuo; ciclo de correr de
  4 frames (run3 nuevo), strike2 para el tercer golpe del combo,
  frame de esquiva. Hojas de 12 frames para los 4 nuevos.
- Combos A-A-A con variantes por dirección y combo aéreo, buffer de
  entrada, ventana de cancelación golpe->golpe y golpe->especial,
  contador visible (hits y daño), hitstop leve, daño creciente por hit.

## Sonido / soundtrack
- Una canción por arena: La Ceiba caribeña (tambor/flauta), The Farm
  House country nocturno (banjo/grillos), La Mina Profunda misteriosa
  (piedra/eco), La Cocina Gigante jazz (ollas/sartenes). Tema de menú
  intro y tema de selección estilo Marvel vs Capcom.
- Golpes por tipo/personaje, tono creciente por combo, pasos por
  superficie (piedra, tierra/heno, roca, madera; pasitos de gallina),
  salto/doble salto/aterrizaje, menús (cursor, confirmar, cancelar,
  VS, arena, skins, pausa), peligros, especiales y ultimates.

## Menús
- Intro nueva: bandas de atardecer, logo grande con sombra, los 8
  luchadores en idle animado, partículas, Arcade/VS CPU/VS Local/
  Skins/Idioma, versión discreta.
- Selección estilo Marvel vs Capcom: parrilla 4x2 de retratos, arte
  grande a cada lado con nombre y skin (toca la placa para cambiar),
  pantalla VS dramática.
- Menú de arena propio: tarjetas con imagen, Regular/Básica por arena.

## Contenido
- 8 luchadores: Caona y Kukú, El Quebrantador, Pollo, Segis, Kaito,
  Doña Sazón, Pepita y Monty. Movesets completos, especiales
  direccionales con arriba+B recuperación con golpe, ultimates, IA.
- 4 arenas en el estilo establecido: La Ceiba, The Farm House
  nocturna, La Mina Profunda, La Cocina Gigante. Regular con peligros
  (raíces, zorro, derrumbe/vagoneta, vapor) y Básica plana.
- Arcade en orden random sin jefe final, dificultad creciente.
- 2 skins adicionales por personaje (16 en total), elegibles en
  selección.
- VS CPU 3 dificultades, VS local 2P, %/ring-out, 3 vidas o 2 min,
  escudo/esquiva/agarre/doble salto, pausa, ES/EN.

## Entrega
Pendiente de CI en esta nota; se actualiza con run, tamaño y SHA-256.
Compilado no es jugable probado: falta la prueba de William en iPhone.
