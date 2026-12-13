# Paquetes de Home Assistant de Auré

Se copian en `/config/packages/` de cada casa y se activan con esto en `configuration.yaml`:

```yaml
homeassistant:
  packages: !include_dir_named packages
```

| Paquete | Qué hace | Qué rellena el instalador |
|---|---|---|
| `aure_avisos.yaml` | `script.aure_avisar`: avisos que llegan a la app aunque esté cerrada (evento `aure_aviso`). | Nada. |
| `aure_tele.yaml` | `script.aure_tele`: abrir apps, enlaces, teclas y canales en Android TV, Samsung, LG o Apple TV. | Marca, mando (`remote.…`) y reproductor (`media_player.…`). |
| `aure_exterior.yaml` | Depuradora por horas baratas del PVPC u horario, avisos de cloro/pH, riego según la previsión, «riega el jardín». | Bomba, sensores de cloro/pH, zonas de riego. Todo viene apagado. |
| `aure_seguridad.yaml` | Alarma (`alarm_control_panel.aure_alarma`), modo vacaciones con simulación de presencia, fugas de agua (cierra la llave), humo/gas, puertas abiertas, órdenes de voz. | Sirena, válvula de agua, sensores de movimiento extra. |
| `aure_musica.yaml` | Música en una o varias salas con Music Assistant, «pon música en toda la casa». | `sala=media_player.x, …` |
