"""Junta las habitaciones dibujadas de una casa en un solo archivo, `aure-casa.jpg`.

Uso: python3 tool/paquete_casa.py <carpeta> <salida.jpg>
La carpeta lleva `casa.json` (como cada casa de assets/casa/viviendas.json), sus imágenes .jpg y `portada.jpg`.
El resultado se sube a Home Assistant en Medios > Mis medios. La app lo encuentra sola al abrirse.
Las casas de los clientes no se guardan nunca en un repositorio público."""
import json, os, struct, sys

carpeta, salida = sys.argv[1:3]
casa = json.load(open(f'{carpeta}/casa.json', encoding='utf-8'))
portada = open(f'{carpeta}/portada.jpg', 'rb').read()
assert portada[:2] == b'\xff\xd8', 'la portada tiene que ser un JPEG'
trozos, sitios, en = [], {}, 0
for e in casa['estancias']:
    for c in e['capas']:
        for clave in ('img', 'tapada'):
            if clave not in c:
                continue
            nombre = c[clave] = os.path.basename(c[clave])
            if nombre not in sitios:
                b = open(f'{carpeta}/{nombre}.jpg', 'rb').read()
                sitios[nombre] = [en, len(b)]; trozos.append(b); en += len(b)
imagenes = b''.join(trozos)
indice = json.dumps({'formato': 1, 'casa': casa, 'imagenes': sitios}, ensure_ascii=False, separators=(',', ':')).encode()
open(salida, 'wb').write(portada + imagenes + indice + struct.pack('<II', len(indice), len(imagenes)) + b'AURECASA')
print(salida, os.path.getsize(salida), 'bytes', len(casa['estancias']), 'estancias', len(sitios), 'imágenes')
