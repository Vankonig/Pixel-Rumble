# Pixel Rumble — Alpha 0.1 (especificación aprobada por discutir, 2026-12-16)

Juego de pelea en plataformas estilo Smash Bros., pixel art, landscape.
Sin tema único: un poco de todo (cada personaje/arena de un mundo distinto).
Estilo gráfico: como el panel 2 del concepto (fantasía detallada, colores cálidos, pixel art premium).
Concepto: workspace/imagine_media/media-generation-create-one-wide-16-9-concept-a-0-a0565804-e895-43f1-bb63-796e09d38307.webp
Controles Alpha: táctiles. Controller support (Xbox/PS/Switch Pro) en una versión posterior.
Nombre: Pixel Rumble (aprobado por William).

## Regla de likeness (William, 2026-12-16, innegociable)

Caona, Kukú y El Quebrantador deben ser los mismos personajes de Borikén, solo pixelados.
Toda arte de ellos se genera desde las referencias oficiales del proyecto Borikén:
- Caona: diario-caona.png + caona-normal.png (pelo negro largo ondulado, cinta tejida con
  disco de oro, pintura roja/blanca en la cara, aretes de concha, collares de conchas/cuentas
  con pendiente de piedra, top tejido de paja, plumas, descalza).
- Kukú: diario-kuku.png (coquí dorado-marrón, barriga crema, ojos ámbar grandes,
  sin collar ni amuleto; dice "co-quí", nunca croa).
- El Quebrantador: diario-quebrantador.png (sombra de raíces/ramas negras retorcidas,
  cuernos de rama, ojos violeta brillantes, núcleo violeta en el pecho, grietas de energía
  violeta; NO un hombre con capucha ni un demonio genérico).
Estilo elegido por William (2026-12-16): opción 2 ultra pixelado (píxel grande, bandas de
color retro), concepts/opcion-2-pixel-ultra.webp. Pidió arreglar a El Quebrantador
(era una masa gigante sin piernas claras); dos arreglos presentados:
concepts/quebrantador-arreglo-a-guerrero.webp (guerrero de raíces, extremidades claras) y
concepts/quebrantador-arreglo-b-monstruo.webp (monstruo-árbol encorvado). Elección: arreglo A, aprobado por William 2026-12-16 con "arranca"; construcción del Alpha 0.1 lanzada ese día.
Prueba anterior: concepts/caona-kuku-vs-quebrantador-pixel.webp
En gameplay El Quebrantador va ~1.5x la altura de Caona (imponente pero jugable),
no gigante como en la ilustración.

## Alpha 0.1 — alcance (una sola cosa bien hecha: que pelear se sienta bien)

1. Una arena: La Ceiba (inspirada en Borikén) — plataforma principal de piedra y oro,
   2 plataformas flotantes laterales, 1 plataforma alta central, fondo con la Ceiba,
   cascada y atardecer. Límites de ring-out por los 4 lados.
2. Dos luchadores jugables:
   - Caona y Kukú (un solo jugador; Kukú acompaña y ataca con ella).
   - El Quebrantador.
3. Modos: Versus contra CPU (3 dificultades) y Versus local 2 jugadores en el mismo
   equipo (controles táctiles divididos: P1 izquierda, P2 derecha).
4. Sistema Smash: porcentaje de daño (más % = más lejos vuela), 3 vidas (stocks)
   o 2 minutos, configurable en la pantalla de versus. Respawn con invencibilidad breve.
5. Movimiento completo: caminar/correr, doble salto, caída rápida, escudo, esquiva
   (rodar), agarre y lanzamiento, ataques aéreos, recuperación (up especial).
6. Controles táctiles: joystick virtual izquierdo (movimiento + dirección de ataques),
   botones A (ataque), B (especial), salto, escudo. Dirección del joystick + botón =
   ataque direccional, como en Smash. Botones grandes, semitransparentes, sin tapar la pelea.
7. Pantallas: título, selección de personaje (con siluetas "?" de futuros desbloqueables),
   versus, pausa (seguir/reiniciar/salir, centrada y contenida), fin de pelea
   (ganador, revancha, menú).
8. Barra de ultimate que se llena peleando; al llenarse, botón de ultimate.
9. Sonido básico: golpes, saltos, ring-out, "¡A pelear!" y conteo 3-2-1. Música de arena.
10. Español/inglés desde el inicio, todo centrado, nada fuera de su caja.

Fuera del Alpha 0.1 (a propósito): online, controller support, más personajes/arenas,
modo Arcade, desbloqueables reales, objetos/items. Eso entra cuando la pelea base
se sienta bien en el iPhone de William.

## Moveset — Caona y Kukú (rápida, ligera, combo; Kukú es su arma a distancia)

- Neutral A: combo de 3 golpes con el disco de oro (rápido, poco daño, empuja al final).
- Lado A: giro con el disco extendido (alcance medio).
- Arriba A: arco de luz dorada sobre la cabeza (anti-aéreo).
- Abajo A: barrida baja con raíces (tumbar).
- Aéreo: patada giratoria; aéreo abajo: Kukú se lanza en picada (meteor si acierta).
- Neutral B — Kukú, ¡ve!: Kukú sale volando en línea recta cantando "co-quí",
  golpea y regresa. Proyectil con cooldown corto. (Kukú nunca croa: dice "co-quí".)
- Lado B — Raíces de la Ceiba: raíces salen del suelo frente a ella y agarran al rival
  1 segundo (setup para combo).
- Arriba B — Vuelo de Kukú (recuperación): Kukú la agarra y suben en espiral dorada.
- Abajo B — Piedra del Sol: carga una gema de sol; al soltar, explosión de luz a su
  alrededor que empuja fuerte (más carga = más empuje, la deja vulnerable).
- Agarre: raíces cortas; lanzamiento hacia arriba con ayuda de Kukú.
- Ultimate — Cuatro Cielos: el cielo gira, Caona y Kukú atacan desde los 4 lados
  en secuencia y cierran con una explosión dorada. Daño grande, empuje enorme.
- Debilidad: ligera, vuela lejos con poco %. Fortaleza: velocidad, recuperación excelente.

## Moveset — El Quebrantador (pesado, lento, pega durísimo; sombras y cristales)

- Neutral A: zarpazo de sombra (lento, daño alto).
- Lado A: puño de cristal negro/violeta (el golpe que más empuja de sus normales).
- Arriba A: cristales que brotan sobre su cabeza.
- Abajo A: golpe al suelo, onda de cristales a ambos lados.
- Aéreo: zarpazo descendente; aéreo abajo: caída en picada con cristal (meteor fuerte,
  pero si falla fuera de la arena, se cae él).
- Neutral B — Fragmento oscuro: lanza un cristal que se clava en la plataforma y
  explota a los 2 segundos (control de espacio).
- Lado B — Embestida de sombra: se convierte en sombra y embiste en línea recta;
  atraviesa escudos pero lo deja abierto si falla.
- Arriba B — Ascenso quebrado (recuperación): sube envuelto en cristales que dañan
  al tocar; recuperación corta y predecible (su gran debilidad).
- Abajo B — Corazón roto: se rodea de cristales girando 1 segundo; refleja proyectiles
  (devuelve a Kukú) y empuja a quien se acerque. Cooldown largo.
- Agarre: garra de sombra que absorbe % (se cura un poco de porcentaje al agarrar).
- Ultimate — La Noche Quebrada: oscurece la arena, cristales gigantes brotan de toda
  la plataforma y una sombra enorme golpea el centro. Daño masivo si estás en el suelo.
- Debilidad: lento, recuperación mala, blanco grande. Fortaleza: peso, daño, agarre que cura.

## Balance inicial (a ajustar con el playtest de William)

- Caona/Kukú: peso ligero, velocidad alta, daño por golpe 4-9%, ultimate 28%.
- El Quebrantador: peso pesado, velocidad baja, daño por golpe 8-16%, ultimate 35%.
- Ring-out típico: Caona sale ~95-110%, Quebrantador ~130-150% con golpes fuertes.

## Estado de construcción (2026-12-16)

Alpha 0.1 implementado completo en local (Swift+SpriteKit, XcodeGen,
landscape, bundle com.vankonig.pixelrumble, 0.1.0 build 1): arena La
Ceiba dibujada en código, sprites ultra pixelados con likeness de
Borikén (preview en concepts/sprites-alpha01-preview.png), movesets
completos, VS CPU 3 dificultades, VS 2P táctil dividido, 3 vidas o
2 minutos, pausa, ES/EN, sonidos sintetizados, icono dentro del
proyecto, smoke test de simulador y workflow de CI con ci-output en
chunks. Auditoría local previa pasada (modos, controles 1P/2P dentro
de pantalla en 852x393/667x375/932x430/1024x768, pausa/reanudar,
textos, YAML y sintaxis del smoke test).

BLOQUEADOR de build: el conector de GitHub devuelve 403 "Resource not
accessible by integration" al crear el repo privado
Vankonig/pixel-rumble, así que no hay CI ni IPA todavía. Paso de
William: crear el repo privado `pixel-rumble` en github.com, añadirlo
a la GitHub App de Muse, y si hace falta pegar el workflow
`.github/workflows/build-ipa.yml` desde la web (como en Cluck or Die).
Entonces se sube el código, corre el CI y se entrega
PixelRumble-Alpha0.1.ipa verificado. Nada se hizo público y nada
facturable se activó.
