# ADR 0009 · OWASP CRS: modo de bloqueo con nivel de paranoia 2

- **Estado:** Aceptado · **Fecha:** 2026-12 · **Relacionados:** ADR 0007, ADR 0008

## Contexto
El borde usa Nginx + ModSecurity v3 con OWASP CRS v4 (imagen `owasp/modsecurity-crs:4.25.2-nginx-lts`,
rama LTS con parches de seguridad). Más paranoia (PL) detecta más ataques ofuscados, pero produce más
falsos positivos, sobre todo en el texto libre que escriben los clientes (direcciones, observaciones).
Un WAF en modo detección no protege; uno mal ajustado bloquea a clientes legítimos.

## Medición (modo `DetectionOnly`, mismo tráfico legítimo: `k8s/pruebas/trafico-legitimo.sh`)
5 POST con direcciones y observaciones reales (apóstrofes, `--`, `#`, `;`, `<urgente>`, tildes) y 3 GET con filtros.

| Nivel | Reglas del CRS disparadas con tráfico legítimo | Ataques del Paso 4 bloqueados |
|---|---|---|
| PL1 | 0 | SQLi y XSS de prueba: sí |
| **PL2** | **942440** (`--`, `#3;`), **942200** (`'Torre Azul'`, `local 1-23`), **942521** (`'andén 2'`), **942131** (`<urgente>`), **920180** (POST sin `Content-Length`) | SQLi y XSS de prueba: sí, con más reglas (puntaje 40 en SQLi) |
| PL2 + exclusiones | **0** | Sí (Paso 4: 403 en P1 y P2) |

## Decisión
- **`SecRuleEngine On`** (bloqueo), **paranoia 2** (`BLOCKING_PARANOIA=2`) y umbral de anomalía de entrada **5**.
- Exclusiones **por ruta y por campo**, nunca globales (`k8s/gateway/REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf`):
  regla 10001 → solo en `POST /api/pedidos` se quitan 942440, 942200, 942521 y 942131 de los campos
  `json.direccion_entrega` y `json.observaciones`. El resto de campos, rutas y reglas siguen activos.
- 920180 **no** se excluye: se corrigió el cliente de prueba para que envíe `Content-Length`.
- Ciclo de cambio: `DetectionOnly` → `waf-hallazgos.sh` → exclusión mínima → `On`, todo versionado.

## Consecuencias
- (+) PL2 detecta variantes ofuscadas que PL1 deja pasar, sin bloquear tráfico legítimo medido.
- (+) Cada exclusión tiene ruta, campo, regla y motivo documentados; se revisan si cambia la API.
- (−) Los dos campos de texto libre quedan sin esas 4 reglas: se compensa con consultas
  parametrizadas en el servicio y con que los valores se guardan como texto, nunca se ejecutan.
- (−) PL2 exige repetir la medición cuando se añadan endpoints con texto libre.
