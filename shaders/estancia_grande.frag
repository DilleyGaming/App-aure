#version 460 core
// Una estancia grande: igual que estancia.frag, con hasta diez capas de luz y agua que se mueve.
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uTam;     // tamaño en pantalla
uniform vec4 uCorte;   // parte de la imagen que se ve: x, y, ancho, alto
uniform vec3 uP0;
uniform vec3 uP1;
uniform vec3 uP2;
uniform vec3 uP3;
uniform vec3 uP4;
uniform vec3 uP5;
uniform vec3 uP6;
uniform vec3 uP7;
uniform vec3 uP8;
uniform vec3 uP9;
uniform vec4 uCalor;   // aire caliente: centro x, centro y, tiempo, fuerza
uniform float uBrillo; // 1 = normal
uniform float uFundido; // a partir de qué altura se funde con el fondo (1 = nada)
uniform vec3 uA0;      // de la imagen al plano del agua (0..1 dentro)
uniform vec3 uA1;
uniform vec3 uA2;
uniform vec2 uLado;    // metros de ancho y de fondo
uniform float uOndas;  // cuánto se mueve
uniform sampler2D uT0;
uniform sampler2D uT1;
uniform sampler2D uT2;
uniform sampler2D uT3;
uniform sampler2D uT4;
uniform sampler2D uT5;
uniform sampler2D uT6;
uniform sampler2D uT7;
uniform sampler2D uT8;
uniform sampler2D uT9;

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
  if (uOndas > 0.01) {
    vec3 h = vec3(v, 1.0);
    float w = dot(uA2, h);
    if (w > 0.0001) {
      vec2 m = vec2(dot(uA0, h), dot(uA1, h)) / w;
      vec2 b = min(m, 1.0 - m) * uLado;
      float k = smoothstep(0.02, 0.4, min(b.x, b.y)) * uOndas;
      if (k > 0.0) {
        vec2 p = m * uLado;
        float z = uCalor.z;
        v += k * vec2(0.0030 * sin(p.y * 5.1 + p.x * 1.3 + z * 1.7) + 0.0018 * sin(p.y * 9.7 - p.x * 2.6 - z * 2.3),
                      0.0014 * sin(p.x * 4.3 - p.y * 2.2 + z * 1.4) + 0.0009 * sin(p.x * 8.9 + p.y * 3.7 - z * 2.6));
      }
    }
  }
  v = clamp(v, vec2(0.001), vec2(0.999));
  vec3 x = vec3(0.0);
  vec3 a;
  a = texture(uT0, v).rgb;
  x += a * a * uP0;
  a = texture(uT1, v).rgb;
  x += a * a * uP1;
  a = texture(uT2, v).rgb;
  x += a * a * uP2;
  a = texture(uT3, v).rgb;
  x += a * a * uP3;
  a = texture(uT4, v).rgb;
  x += a * a * uP4;
  a = texture(uT5, v).rgb;
  x += a * a * uP5;
  a = texture(uT6, v).rgb;
  x += a * a * uP6;
  a = texture(uT7, v).rgb;
  x += a * a * uP7;
  a = texture(uT8, v).rgb;
  x += a * a * uP8;
  a = texture(uT9, v).rgb;
  x += a * a * uP9;
  x *= 1.25;
  float l = dot(x, vec3(0.2126, 0.7152, 0.0722));
  float k = clamp((l - 0.8) / 6.0, 0.0, 0.55);
  x = mix(x, vec3(l), k) * 0.62;
  vec3 y = clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
  y = pow(y, vec3(0.4348)) * uBrillo;
  y += (fract(sin(dot(q * uTam, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
  float op = uFundido >= 1.0 ? 1.0 : 1.0 - smoothstep(uFundido, 1.0, q.y);
  fragColor = vec4(clamp(y, 0.0, 1.0) * op, op);
}
