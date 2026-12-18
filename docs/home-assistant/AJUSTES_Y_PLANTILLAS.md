# Ajustes de casa y plantillas (parte de Claude, §6 del asistente)

Estado: **hecho y funcionando en la casa de Dani** (18/12/2026). Nada de lo que hay
abajo lleva ya los aparatos de la casa de Dani escritos a mano: todo sale de
ajustes (helpers) o de los parámetros de una plantilla (blueprint).

Copia de lo anterior en la caja: `/homeassistant/aure_copias/antes_de_plantillas_2026-12-18.json`
y `/homeassistant/aure_copias/aure_avisos_antes_plantillas.yaml`.

## 1. Ajustes de casa (el asistente los rellena con `input_text.set_value`)

| Ajuste | Qué guarda | Casa de Dani | Paso del asistente |
|---|---|---|---|
| `input_text.aure_luz_ambiente` | La luz que hace fuego, colores y luz tenue en los modos | `light.luz_dormitorio` ("Luz tele") | P11 (Modos) |
| `input_text.aure_luces_apagar_en_modos` | Luces que se apagan en cine y chimenea (separadas por comas, puede ir vacío) | `light.innr_rb_282_c` | P11 |
| `input_text.aure_tele_mando` (ya existía) | `remote.*` de la tele principal | `remote.sony_kd_43xh8596` | P6 (Tele) |
| `input_text.aure_tele_reproductor` (ya existía) | `media_player.*` de la tele principal | `media_player.sony_kd_43xh8596` | P6 |
| `input_select.aure_tele_marca` (ya existía) | Marca de la tele | `android_tv` | P6 |

Si un ajuste está vacío o no tiene el dominio correcto, los scripts usan `none`
(no fallan, simplemente no tocan ese aparato).

Quién los lee:

- `script.aure_modo_cine`, `aure_modo_fiesta`, `aure_modo_chimenea`, `aure_modo_normal`
  y `aure_luz_fuego`: primer paso `aure_ajustes_de_casa` (variables `luz_ambiente`,
  `luces_apagar`, `tele_mando`, `tele_reproductor`).
- `automation.aure_autorreparacion` (recarga la tele si lleva 10 min sin responder).
- `automation.aure_luz_que_sigue_el_dia` (no toca la luz de ambiente).
- `script.aure_avisar` (`packages/aure_avisos.yaml`: filtro del aviso falso de Spotify).

**Haspeer:** `script.aure_poner_en_tele` es tuyo y todavía usa la Sony escrita a mano.
Cuando lo regeneres, que lea `input_text.aure_tele_mando` / `aure_tele_reproductor`
igual que los modos.

## 2. Plantillas (blueprints)

Están en la caja en `/homeassistant/blueprints/automation/aure/` (copia en
`docs/home-assistant/blueprints/`). Tienen que ir en la **caja maestra**.

El asistente crea cada automatización con:

```
POST /api/config/automation/config/<id>
{ "alias": "...", "description": "...",
  "use_blueprint": { "path": "aure/<plantilla>.yaml", "input": { ... } } }
```

Usa `prepare → confirm → undo` de home_admin: el *undo* es borrar la automatización
(si era nueva) o volver a guardar su configuración anterior.

### 2.1 `aure/luz_al_pasar.yaml` — Luz al pasar (P5, por cada sensor de paso)

| Parámetro | Obligatorio | Por defecto | Casa de Dani |
|---|---|---|---|
| `sensor` (binary_sensor) | sí | — | `binary_sensor.dormitorio_sensor_de_presencia` |
| `luz` (light) | sí | — | `light.innr_rb_282_c` |
| `marca` (input_boolean propio) | sí | — | `input_boolean.pasillo_encendido_por_sensor` |
| `sensor_luz` (sensor) | no | vacío | `sensor.dormitorio_sensor_de_presencia_ultimo_estado_de_iluminacion` |
| `umbral_lux` | no | 30 | — |
| `brillo_dia` / `brillo_noche` | no | 100 / 10 | 100 / 10 |
| `noche_desde` / `noche_hasta` | no | 23:00 / 07:00 | igual |
| `segundos_apagado` | no | 0 | 0 |
| `minutos_tope` | no | 5 | 5 |

El asistente tiene que **crear antes el input_boolean** `marca` (uno por automatización),
por ejemplo `input_boolean.<estancia>_encendido_por_sensor`.

### 2.2 `aure/luz_al_sentarse.yaml` — Luz al sentarse (P5, sensores por zonas tipo FP2)

| Parámetro | Obligatorio | Por defecto | Casa de Dani |
|---|---|---|---|
| `zona` | sí | — | `binary_sensor.salon_sofa` |
| `presencia_sala` | sí | — | `binary_sensor.salon_presencia` |
| `otras_zonas` (lista) | no | [] | mesa, entrada, zona_2, zona_5 |
| `luz` | sí | — | `light.luz_dormitorio` |
| `marca` (input_boolean propio) | sí | — | `input_boolean.luz_tele_encendida_por_sensor` |
| `sensor_luz` | no | vacío | `sensor.salon_luz_ambiente` |
| `umbral_lux` | no | 30 | 30 |
| `desde` / `hasta` | no | 20:00 / 07:00 | igual |
| `hora_noche` | no | 21:45 | igual |
| `brillo_dia` / `brillo_tarde` / `brillo_noche` | no | 80 / 40 / 10 | igual |
| `kelvin_dia` / `kelvin_tarde` / `kelvin_noche` | no | 4000 / 2400 / 2200 | igual |
| `segundos_levantarse` | no | 15 | 15 |
| `segundos_sala_vacia` | no | 30 | 30 |

### 2.3 `aure/quitar_ambiente.yaml` — Quitar fuego o colores al cambiar lo que se ve (P11, una por casa)

Parámetros: `tele_mando`, `tele_reproductor`, `luz` (los mismos valores que los
ajustes de §1) y `zona` (opcional, la zona del sofá). Los horarios y brillos para
volver a blanco tienen los mismos valores por defecto que 2.2; si en P5 se cambian,
pasar los mismos aquí.

### 2.4 `aure/calefactor_seguridad.yaml` — Apagado de seguridad (P4)

Cuando en P4 un enchufe se marca como **calefactor**, crear (o ampliar) esta
automatización: `enchufes` = lista de `switch.*`, `horas` = 2 por defecto.
Casa de Dani: `[switch.dormitorio_cargador]`, 2 h.

## 3. Fijas para todas las casas (sin parámetros, van en la caja maestra)

`script.aure_modo_cine/fiesta/chimenea/normal`, `aure_luz_fuego`, `aure_alternar_colores`,
`automation.aure_modos_voz`, `aure_tele_voz`, `aure_autorreparacion`,
`packages/aure_avisos.yaml`, `packages/aure_seguridad.yaml`. Solo leen los ajustes de §1.

## 4. Otros cambios de hoy

- **"Volver a lo de antes" ya no se queda pillado.** `input_text.aure_antes_del_modo`
  ahora guarda la hora (`ACTIVO|app|on/off|timestamp`). Si tiene más de 3 horas, o si la
  tele está apagada al empezar un modo, se considera viejo y se vuelve a apuntar lo
  que hay ahora. Antes se había quedado `ACTIVO` de una prueba antigua y al quitar un
  modo habría apagado la tele.
- **Atajos aprendidos mal (desactivados, no borrados):**
  `automation.aure_atajo_pon` ("pon" ponía la Luz tele en cian),
  `automation.aure_atajo_pone_el_modo_fiesta` (ponía la luz en rojo en vez del modo fiesta
  y se saltaba la comprobación de identidad) y `automation.aure_atajo_al_calentito`
  (apagaba el calefactor). **Haspeer:** el aprendizaje de atajos no debería guardar
  órdenes de una sola palabra, ni nada que sea un modo o un aparato de seguridad.
