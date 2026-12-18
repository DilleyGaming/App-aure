# Caja Maestra — Home Assistant Green

## Objetivo y alcance

Este procedimiento produce una **copia maestra cifrada, restaurable y verificable** para Home Assistant Green con SONOFF Zigbee 3.0 USB Dongle Plus **ZBDongle-E**, sin reutilizar una instalación doméstica ni datos de Dani. La caja se genera en sala limpia y contiene únicamente identidades, redes y credenciales sintéticas de entrega.

La validación de privacidad se ejecuta sobre una copia de inspección **descifrada**. El artefacto entregable sigue siendo el backup cifrado creado/restaurado por las herramientas oficiales de Home Assistant. El validador no descifra SecureTar ni sustituye una prueba de restauración.

## Material y custodia

- Home Assistant Green y fuente oficiales; ZBDongle-E identificado por número de inventario.
- Imagen estable oficial de **HAOS para Green**, descargada desde Home Assistant. Registrar URL, versión y hash publicado.
- Estación limpia, actualizada y desconectada de redes personales; red temporal sin nombres, dominios o credenciales reales.
- Almacenamiento cifrado para trabajo temporal y soporte de entrega nuevo.
- Dos custodios: uno genera y otro revisa manifiesto, informe y restauración.
- Clave de emergencia/contraseña del backup en un canal y custodio distintos del backup. Nunca incluirla en el manifiesto ni en Git.

## 1. Generación en sala limpia

1. Inventariar y fotografiar precintos. Borrar de forma verificable los soportes reutilizados o usar soportes nuevos.
2. Instalar exclusivamente HAOS oficial para Green. No importar snapshots, bases de datos, `.storage`, YAML, llaves SSH, cuentas cloud ni exportaciones de otra instalación.
3. Completar el onboarding con datos sintéticos: usuario de fábrica, zona, coordenadas, SSID, host, correo y credenciales que no correspondan a ninguna persona o domicilio. Marcar esos identificadores como secretos de entrega, no como datos de producción.
4. Actualizar Core, Supervisor, OS y complementos a las versiones aprobadas; registrar versiones exactas antes de crear la copia.
5. Conectar el ZBDongle-E mediante alargador USB. Registrar modelo, revisión y firmware. Elegir **una sola** pila (ZHA o Zigbee2MQTT), documentarla y no compartir el coordinador entre ambas. No emparejar dispositivos domésticos reales; para la prueba usar dispositivos de laboratorio reseteados.
6. Configurar únicamente integraciones incluidas en el producto. Desactivar telemetría/cloud no requerida. Confirmar que no existen históricos, personas, zonas, calendarios, multimedia ni tokens heredados.
7. Detener cambios y automatizaciones. Exportar inventario lógico y versiones. Crear un backup completo de inspección sin protección sólo dentro del volumen temporal cifrado.

## 2. Puerta de privacidad

Preparar fuera del repositorio un denylist con una variante por línea: nombres, alias, correos, direcciones, SSID, hostnames, IDs de dispositivos/cuentas y demás identificadores prohibidos. El emparejamiento normaliza mayúsculas, acentos y puntuación. No guardar ese denylist ni los artefactos en Git.

```bash
python3 tool/backup_privacy/validator.py backup-inspeccion.tar \
  --denylist /media/custodia/denylist.txt \
  --allowlist /media/custodia/allowlist-revisada.json \
  --report /media/custodia/informe-privacidad.json
```

Resultado exigido: código `0`, `status: pass`, cero hallazgos y SHA-256 igual al de la copia inspeccionada. Los códigos `2` (hallazgos) y `3` (entrada insegura, límite, formato o cifrado) bloquean la entrega. El informe sólo conserva token de ubicación no reversible, detector y fingerprint; jamás la ruta ni el valor originales. Los identificadores del denylist no se pueden exceptuar.

El escáner no extrae tar y rechaza rutas absolutas/transversales, enlaces, dispositivos, miembros/tamaños/profundidad/ratio excesivos y una entrada exterior superior a `--max-input-mib`. El SHA exterior se calcula en streaming durante una única lectura limitada. Recorre tar anidados, nombres normalizados de miembros, `uname`/`gname`, metadatos PAX acotados, JSON, YAML/texto y tablas/filas SQLite en orden determinista. Todo binario no inspeccionable bloquea la entrega salvo una regla v2 con **SHA-256 completo y tipo exactos**; no se permiten comodines. La raíz lógica constante `backup` hace que renombrar el tar exterior no cambie fingerprints ni informe. Los errores de sistema se sanean para no filtrar rutas.

## 3. Backup maestro cifrado

1. Sin reanudar actividad ni cambiar configuración, crear desde Home Assistant el backup completo final con protección/cifrado oficial y contraseña aleatoria fuerte. Para una versión de HA que use SecureTar/emergency kit, conservar el kit/clave de emergencia por separado.
2. Descargar el artefacto cifrado directamente al soporte de custodia. No intentar “cifrar” un tar manualmente ni renombrar archivos.
3. **Verificación fuerte:** usando la ruta oficial de Home Assistant/securetar compatible con esa versión y la clave correcta, descifrar temporalmente una copia del backup final en el volumen cifrado aislado. Ejecutar otra vez el validador y exigir `pass`. Si la API/herramienta oficial no está disponible, marcar la validación del backup final como pendiente y bloquear la liberación; no simular descifrado.
4. Mantener la copia descifrada únicamente en el volumen aislado hasta crear y verificar la atestación final. Después destruirla de forma segura junto con sus temporales, conservando sólo el informe saneado. El informe vincula privacidad al SHA-256 de la copia descifrada y la atestación vincula esa inspección al artefacto cifrado.

## 4. Manifiesto canónico y atestación firmada

La liberación usa `tool/backup_attestation/attest.py`: vincula SHA-256 y tamaño del backup cifrado, copia descifrada inspeccionada e informe; SHA-256/versión del validador; versiones de herramientas; e ID de evidencia del simulacro. El generador exige que el informe sea `pass`, que su `backup_sha256` coincida con la inspección y que su versión coincida con la declarada.

La serialización canónica v1 es UTF-8 sin BOM, claves ordenadas por punto de código Unicode, separadores exactos `,`/`:`, sin espacio, y un único LF final. Sólo admite strings NFC sin controles, enteros ±(2^53−1), booleanos, null, arrays y objetos. Rechaza floats, claves duplicadas, números no finitos y bytes no canónicos. La firma cubre el archivo completo incluido el LF. El `release_id` obligatorio es `ha-green-<UTC compacta>-<primeros 32 hex del SHA cifrado>`: timestamp más 128 bits del hash evitan nombres ambiguos/colisiones prácticas.

Generar una vez la clave Ed25519 **offline**; no guardar ni entregar la privada:

```bash
openssl genpkey -algorithm ED25519 -out /custodia-offline/release-private.pem
openssl pkey -in /custodia-offline/release-private.pem -pubout -out release-public.pem
```

Después del simulacro, crear y verificar la atestación (registrar versiones exactas, no placeholders):

```bash
python3 tool/backup_attestation/attest.py create \
  --encrypted ha-green-master.tar --inspection backup-inspeccion-final.tar \
  --report informe-privacidad.json --validator tool/backup_privacy/validator.py \
  --validator-version 2.0.0 --restore-evidence-id restore:AAAA-NNN \
  --tool-versions '{"home_assistant":"<exacta>","openssl":"<exacta>","securetar":"<exacta>"}' \
  --private-key /custodia-offline/release-private.pem \
  --manifest manifest.json --signature manifest.sig

python3 tool/backup_attestation/attest.py verify \
  --encrypted ha-green-master.tar --inspection backup-inspeccion-final.tar \
  --report informe-privacidad.json --validator tool/backup_privacy/validator.py \
  --manifest manifest.json --signature manifest.sig --public-key release-public.pem
```

Renombrar el directorio de entrega con el `release_id` impreso. Verificar de nuevo tras copiar al soporte. Publicar backup cifrado, manifiesto, firma, informe y clave pública autenticada; **no** publicar inspección descifrada ni privada. Destruir la inspección sólo después de verificar. El procedimiento completo y algoritmo están en `tool/backup_attestation/README.md`.

## 5. Simulacro obligatorio de restauración

1. Usar otro Green borrado o un entorno de prueba oficialmente soportado y compatible; nunca sobrescribir el maestro de generación.
2. Verificar firma y SHA-256 **antes** de abrir el backup. Restaurar mediante el flujo oficial de onboarding/backup de Home Assistant, suministrando la contraseña o clave de emergencia desde el canal separado.
3. Esperar a que terminen migraciones. Verificar arranque, login sintético, versiones, Supervisor saludable, complementos, automatizaciones y ausencia de errores de restauración.
4. Conectar el ZBDongle-E de laboratorio y comprobar que la pila elegida reconoce el coordinador con el firmware documentado. Probar un dispositivo de laboratorio reseteado; no usar dispositivos personales.
5. Reiniciar en frío y repetir salud básica. Confirmar que no aparecen entidades, históricos, ubicaciones, notificaciones ni cuentas ajenas al fixture sintético.
6. Borrar el equipo de prueba. Registrar resultado, fecha UTC, versiones, operador/revisor e ID de evidencia no sensible. Usar ese ID como `restore_evidence_id`, generar la atestación definitiva y verificar su firma.

Un backup que no haya superado este simulacro no puede llamarse “restaurable”. Repetir el simulacro después de cualquier actualización de HAOS/Core, firmware, complementos o procedimiento.

## 6. Entrega y recuperación

Entregar: backup cifrado, manifiesto, checksum, firma, clave pública, informe de privacidad saneado y guía de restauración correspondiente a las versiones fijadas. Entregar la clave de emergencia por otro canal. Mantener al menos dos copias cifradas verificadas, con custodia y rotación documentadas. La persona receptora verifica firma/hash antes de restaurar y cambia todas las credenciales sintéticas tras la primera entrada.

## Limitaciones y criterio de parada

- SecureTar cifrado se rechaza de forma cerrada: sólo herramientas oficiales y la clave de emergencia pueden producir la copia inspeccionable. No se adivinan claves ni se finge descifrado.
- La detección por patrones tiene falsos positivos y negativos; binarios propietarios y formatos no reconocidos no son una prueba exhaustiva. Complementar con revisión humana e inventario de procedencia.
- El allowlist sólo acepta detector+ruta+fingerprint exactos y revisados; nunca permite un identificador del denylist.
- Un checksum prueba integridad, no autenticidad; la firma y la custodia aportan autenticidad.
- Cualquier hash incorrecto, firma inválida, hallazgo, límite excedido, diferencia de versión o restauración incompleta implica **parar, corregir, regenerar y repetir todas las puertas**.
