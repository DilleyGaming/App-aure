#version 460 core
// Una habitación: suma sus capas de luz (día, noche, lámparas, tele) como lo haría una cámara.
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uTam;     // tamaño en pantalla
uniform vec4 uCorte;   // parte de la imagen que se ve: x, y, ancho, alto
uniform vec3 uP0;      // fuerza y color de cada capa
uniform vec3 uP1;
uniform vec3 uP2;
uniform vec3 uP3;
uniform vec4 uCalor;   // aire caliente: centro x, centro y, tiempo, fuerza
uniform float uBrillo; // 1 = normal
uniform float uFundido; // a partir de qué altura se funde con el fondo (1 = nada)
uniform sampler2D uT0;
uniform sampler2D uT1;
uniform sampler2D uT2;
uniform sampler2D uT3;

out vec4 fragColor;

void main() {
  vec2 q = FlutterFragCoord().xy / uTam;
  vec2 v = uCorte.xy + q * uCorte.zw;
  if (uCalor.w > 0.01) {
    vec2 e = (v - uCalor.xy) / vec2(0.12, 0.34);
    vec2 f = vec2(e.x, max(e.y, 0.0) * 3.0 + min(e.y, 0.0));
    float k = exp(-dot(f, f) * 1.6) * uCalor.w;
    v += k * 0.0013 * vec2(sin(v.y * 88.0 + uCalor.z * 3.1) + 0.6 * sin(v.y * 151.0 + uCalor.z * 5.3 + v.x * 40.0),
                           0.35 * sin(v.x * 96.0 + uCalor.z * 2.7));
  }
  v = clamp(v, vec2(0.001), vec2(0.999));
  vec3 a = texture(uT0, v).rgb;
  vec3 b = texture(uT1, v).rgb;
  vec3 c = texture(uT2, v).rgb;
  vec3 d = texture(uT3, v).rgb;
  vec3 x = (a * a * uP0 + b * b * uP1 + c * c * uP2 + d * d * uP3) * 1.25;
  float l = dot(x, vec3(0.2126, 0.7152, 0.0722));
  float k = clamp((l - 0.8) / 6.0, 0.0, 0.55);
  x = mix(x, vec3(l), k) * 0.62;
  vec3 y = clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
  y = pow(y, vec3(0.4348)) * uBrillo;
  y += (fract(sin(dot(q * uTam, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
  float op = uFundido >= 1.0 ? 1.0 : 1.0 - smoothstep(uFundido, 1.0, q.y);
  fragColor = vec4(clamp(y, 0.0, 1.0) * op, op);
}
