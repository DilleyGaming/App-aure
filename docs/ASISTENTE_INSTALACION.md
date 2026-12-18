# Auré · Asistente de instalación

Diseño funcional (Claude, 18/12/2026). Lo programa Haspeer en la app y en su servidor; Claude prepara la parte de Home Assistant y lo prueba en una casa real antes de darlo por bueno.

## 0. Objetivo y reglas

Un instalador (Dani o un técnico) monta una casa nueva **desde el móvil, en una tarde, sin tocar Home Assistant ni YAML**, y se la entrega al cliente funcionando.

Reglas que no se negocian:

1. **Misma app.** Vive dentro de "Modo instalador" (ya existe `lib/screens/instalador.dart`). El cliente nunca lo ve.
2. **Todo cambio sigue `preparar → confirmar`** y es **deshacible**, reutilizando `AURE_HOME_ADMIN_API.md` (`/v1/home/admin/prepare|confirm|undo|audit`). Nada se escribe en Home Assistant sin confirmación.
3. **Se puede parar y retomar** en cualquier paso. El progreso se guarda en el servidor y en el móvil.
4. **Sin secretos en la app.** Ninguna contraseña del cliente pasa por el instalador: cada persona pone la suya en su móvil.
5. **No se recargan scripts ni automatizaciones mientras la casa está en uso** (recargar mata los scripts en marcha). Las plantillas se aplican en un paso explícito y con aviso.
6. **Nada de entity_id fijos.** Todo lo que hoy está escrito a mano para la casa de Dani (`light.luz_dormitorio`, `switch.dormitorio_cargador`, `remote.sony_kd_43xh8596`…) pasa a leerse de ajustes de la casa (ver §6).
7. **Prueba final obligatoria.** No se puede "entregar" una casa con aparatos que no responden, sin estancia o sin copia de seguridad.

## 1. Roles y acceso

| Rol | Qué puede | Cómo entra |
|---|---|---|
| Instalador | Todo el asistente, en las casas que monta | Cuenta de instalador + PIN de instalador. Acceso temporal a cada casa |
| Dueño | Usar la casa, renombrar/mover, invitar, permitir soporte | Su cuenta, creada en la entrega |
| Miembro | Usar la casa | Invitado por el dueño |
| Invitado | Lo que le permita el dueño, con caducidad | QR de invitado (ya diseñado) |

- El acceso de instalador a una casa **caduca al entregarla**. Si el dueño lo permite, queda un acceso **de soporte**, solo lectura + diagnóstico, revocable desde la app del dueño y con registro.
- Todo lo que hace el instalador queda en la auditoría (`/v1/home/admin/audit`).

## 2. Caja maestra

Cada caja sale de fábrica igual. Haspeer prepara el procedimiento (imagen o copia de seguridad maestra) con:

- Home Assistant + complementos (Music Assistant, File editor, Mosquitto, etc.).
- Todos los paquetes Auré (`aure_*.yaml`), scripts Auré y automatizaciones **plantilla**, desactivadas hasta que el asistente las configure.
- Helpers de ajustes de casa vacíos (§6).
- Copias automáticas diarias (7 copias) y `aure_autorreparacion` activadas.
- Un fichero de versión de plantilla (`aure_plantilla_version`) para saber qué tiene cada casa y poder actualizarla.
- Sin cuentas, tokens, nombres ni datos de la casa de Dani.

## 3. Pantallas, paso a paso

Entrada: **Ajustes → Modo instalador → PIN** → tres opciones: **Nueva instalación**, **Continuar instalación** (si hay una a medias), **Comprobar casa** (la pantalla actual).

Cada paso muestra arriba "Paso X de 12", se puede saltar (queda marcado como pendiente) y tiene "Atrás" sin perder lo hecho.

### P1 · Conectar con la caja
- Busca la caja en el WiFi (zeroconf `_home-assistant._tcp`) o lee el **QR de la pegatina de la caja** (ya hay `escanear.dart`).
- Entra con la cuenta de instalador. Comprueba: versión de la plantilla Auré, internet, hora y zona horaria.
- Si algo falla, dice qué hacer en una frase ("Conecta la caja al router con el cable").

### P2 · Datos de la casa
- Nombre de la casa, país (España / Emiratos), ubicación aproximada (para el tiempo y el sol), idioma principal.
- Tipo: piso, chalet o villa → propone plantilla de estancias.

### P3 · Estancias
- Propone estancias según el tipo de casa; el instalador marca, renombra o añade.
- Alias automáticos: sin tildes y sinónimos (salón → salon, comedor, sala; dormitorio → habitación, cuarto; baño → bano, aseo). Editables.
- Acciones de `home_admin`: crear, renombrar, borrar estancias.

### P4 · Aparatos
- Botón **Buscar aparatos**:
  - Zigbee: abre emparejamiento 4 minutos con cuenta atrás e instrucciones ("mantén pulsado el botón 5 s hasta que parpadee").
  - WiFi, Matter, HomeKit: muestra lo que Home Assistant ha descubierto y pide aceptarlo uno a uno.
- Para cada aparato nuevo, una tarjeta:
  1. **Identificar:** la luz parpadea, el enchufe hace clic, el altavoz suena. "¿Dónde está?" → estancia.
  2. **Nombre** sugerido ("Luz pasillo") y alias sugeridos.
  3. **Para enchufes: ¿qué hay conectado?** Lámpara, calefactor/radiador, bomba de piscina, cargador, otro. **Calefactor** → activa automáticamente el apagado de seguridad de 2 h y lo excluye de "enciende todo". Bomba → pasa al paso de exterior.
  4. Confirmar (prepare → confirm).
- Lista de "sin estancia" siempre visible hasta que quede vacía.

### P5 · Sensores
- Presencia/movimiento: estancia y **qué hace** (elige plantilla, §6):
  - "Encender una luz al pasar" (pasillo, baño) → luz, nivel de noche, tiempo de apagado.
  - "Encender una luz al sentarse" (zona del sofá) → luz, horario, niveles día/noche.
  - "Solo para la alarma y los avisos".
- **Prueba en vivo:** "Camina por delante del sensor" → la pantalla muestra Detectado / Nadie en tiempo real. Si se queda detectando con la sala vacía, propone bajar sensibilidad o girarlo (lo que pasó en casa de Dani).
- Puertas, ventanas, agua, humo → quedan en seguridad (P9).

### P6 · Tele
- Marca (Android TV / Google TV, Samsung, LG, Apple TV) → emparejar (Android TV: código en pantalla).
- Guarda mando y reproductor en los ajustes de casa.
- **Prueba guiada:** encender, apagar, volumen, abrir YouTube, volver a la TDT (botón TV). Marca qué apps tiene instaladas (Netflix, Prime, Disney+, Spotify…).
- Si hay varias teles, se repite por estancia.

### P7 · Personas y servicios
- Quién vive en la casa (nombres). El instalador **no** conecta cuentas: deja cada servicio en "pendiente de la persona".
- Tras la entrega, cada persona, desde su móvil, conecta su Spotify (OAuth oficial) y elige su perfil de Netflix.

### P8 · Exterior (si hay)
- Piscina: qué enchufe es la bomba, horas mínimas al día, tarifa (PVPC en España).
- Riego: zonas y válvulas, sensor de lluvia o previsión.

### P9 · Seguridad
- Qué sensores forman parte de la alarma, sirena (si hay), tiempos de entrada y salida.
- Fijo, no configurable: **desactivar por voz solo con persona de la casa identificada** (ya en `aure_seguridad.yaml`) y aviso de intento.
- Prueba: armar → abrir una puerta → ver el aviso → desarmar desde la app.

### P10 · Voz
- Micrófonos/altavoces por estancia ("asígnale una estancia" ya existe en instalador.dart).
- Prueba por estancia: "Probar voz" (ya existe) + decir "enciende la luz" en esa estancia.

### P11 · Modos
- **Luz de ambiente** del salón (la que usan cine, fiesta, chimenea y sofá) y **tele del salón**.
- Prueba rápida: modo cine 5 s → modo normal (debe volver a lo que había antes).

### P12 · Comprobación final (obligatoria)
- La pantalla actual de "Comprobar casa" más:
  - 0 aparatos sin respuesta, 0 sin estancia, 0 micrófonos sin estancia.
  - Ningún bucle activo (colores, fuego).
  - Alarma probada.
  - **Copia de seguridad hecha ahora** y copias automáticas activas.
- Si algo falla, no deja entregar y dice qué arreglar.

### P13 · Entrega
- **Crear el dueño:** genera una invitación de un solo uso (QR o enlace, caduca en 24 h). El cliente instala Auré, la escanea y pone **su** contraseña en **su** móvil.
- **Informe de entrega (PDF):** estancias, aparatos, sensores y qué hacen, modos, seguridad, fecha, versión de plantilla, instalador. Se manda al dueño.
- **Acceso del instalador:** se cierra. Pregunta al dueño si permite acceso de soporte (sí/no, revocable).

## 4. Retomar y deshacer

- El progreso (paso actual, qué está hecho, qué está pendiente) se guarda en el servidor por casa y se puede continuar desde otro móvil de instalador.
- Cada paso aplicado se puede deshacer desde el historial (`undo`), incluidas las plantillas de automatización.

## 5. Lo que necesita el servidor (Haspeer)

Reutilizar `home_admin` para nombres, estancias y alias. Nuevos endpoints, todos con prepare → confirm cuando cambian algo:

| Endpoint | Para qué |
|---|---|
| `GET /v1/install/status` | Versión de plantilla, internet, hora, paso actual, pendientes |
| `POST /v1/install/discover` | Lanza descubrimiento (Zigbee permit join 240 s, flujos descubiertos) y devuelve aparatos nuevos |
| `POST /v1/install/identify` | Parpadear / clic / sonido de un aparato |
| `GET /v1/install/live/{entity}` | Estado en vivo de un sensor (para la prueba de caminar) |
| `POST /v1/install/settings` | Guardar ajustes de casa (§6) |
| `POST /v1/install/template` | Crear una automatización desde plantilla con sus parámetros |
| `POST /v1/install/check` | Comprobación final (P12) |
| `POST /v1/install/handover` | Invitación del dueño + cierre de acceso de instalador |
| `GET /v1/install/report.pdf` | Informe de entrega |

## 6. Ajustes de casa y plantillas (parte de Claude en Home Assistant)

Hoy los scripts de modos y automatizaciones tienen entity_id de la casa de Dani escritos a mano. Claude los convertirá para que lean estos ajustes (helpers que el asistente rellena):

| Ajuste | Ejemplo en casa de Dani |
|---|---|
| `input_text.aure_luz_ambiente` | light.luz_dormitorio ("Luz tele") |
| `input_text.aure_tele_mando` / `aure_tele_reproductor` (ya existen) | remote / media_player de la Sony |
| `input_select.aure_tele_marca` (ya existe) | android_tv |
| `input_text.aure_zona_sofa` | binary_sensor.salon_sofa |
| `input_text.aure_presencia_salon` | binary_sensor.salon_presencia |
| `input_text.aure_calefactores` | switch.dormitorio_cargador |

Plantillas de automatización (parámetros entre paréntesis):

1. **Luz al pasar** (sensor, luz, % noche, segundos de apagado, umbral de oscuridad).
2. **Luz al sentarse** (zona, presencia de la sala, luz, horario, niveles día/noche/tarde, segundos de apagado).
3. **Calefactor: apagado de seguridad** (enchufe, horas máximas).
4. **Piscina** y **riego** (ya existen en `aure_exterior.yaml`, se parametrizan).
5. Fijas para todas las casas, sin parámetros: modos cine/fiesta/chimenea/normal con "volver a lo de antes", avisos, autorreparación, seguridad por voz, tele por voz.

## 7. Pruebas de aceptación (las hace Claude en una casa real)

1. Crear una estancia "Prueba" y deshacerla.
2. Emparejar un aparato Zigbee desde cero, identificarlo, nombrarlo y moverlo.
3. Marcar un enchufe como calefactor → comprobar apagado a las 2 h (acelerado en prueba) y que "enciende todo" no lo enciende.
4. Configurar "luz al pasar" con un sensor y comprobarlo andando.
5. Tele: encender, apagar, YouTube, TDT.
6. Modos con la luz de ambiente nueva, y "volver a lo de antes".
7. Alarma: armar, abrir puerta, aviso, desarmar desde la app; desarmar por voz sin identificar → rechazado.
8. Comprobación final con un aparato desenchufado → no deja entregar.
9. Entrega: invitación del dueño, cierre del acceso de instalador, informe PDF.
10. Cortar la conexión a mitad de un paso → al volver, continúa donde estaba sin duplicar nada.
11. Que no se recargue ningún script mientras hay un modo activo.
12. Ningún secreto en la app ni en los registros.

## 8. Fases

- **Fase 1 (mínimo para el primer cliente):** P1, P2, P3, P4, P10, P12, P13 sin PDF.
- **Fase 2:** P5 con plantillas, P6, P9, P11, informe PDF.
- **Fase 3:** P8 exterior, varias teles, panel web de soporte.

Todo en ramas de prueba con APK de prueba; nada a `app-aure` sin pasar las pruebas de §7.
