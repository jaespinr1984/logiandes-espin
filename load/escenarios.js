// LogiAndes · Tarea 7: perfiles de carga contra la API a través del borde (TLS + WAF + JWT).
//   PERFIL = moderada | rampa | pico | sostenida        BASE = carga media en solicitudes/s (8)
// Modelo abierto (arrival-rate): k6 mantiene la tasa aunque la API se ponga lenta, como clientes reales.
import http from 'k6/http';
import { check, fail } from 'k6';

const PERFIL = __ENV.PERFIL || 'rampa';
const BASE = Number(__ENV.BASE || 8);

const ETAPAS = {
  // carga moderada para dimensionar los requests (Paso 1)
  moderada:  [{ target: BASE, duration: '30s' }, { target: BASE, duration: '6m' }],
  // crecimiento gradual hasta 3x la carga media, meseta y descenso
  rampa:     [{ target: BASE, duration: '2m' }, { target: 3 * BASE, duration: '10m' },
              { target: 3 * BASE, duration: '4m' }, { target: 0, duration: '2m' }],
  // salto brusco a 6x durante 3 min y regreso a la carga media
  pico:      [{ target: BASE, duration: '1m' }, { target: BASE, duration: '4m' },
              { target: 6 * BASE, duration: '10s' }, { target: 6 * BASE, duration: '3m' },
              { target: BASE, duration: '10s' }, { target: BASE, duration: '6m' }],
  // carga media constante durante DURACION (experimentos de chaos/)
  constante: [{ target: BASE, duration: '15s' }, { target: BASE, duration: __ENV.DURACION || '5m' }],
  // carga constante de 2x durante 22 min
  sostenida: [{ target: 2 * BASE, duration: '1m' }, { target: 2 * BASE, duration: '22m' }, { target: 0, duration: '30s' }],
};
if (!ETAPAS[PERFIL]) throw new Error(`PERFIL desconocido: ${PERFIL}`);

export const options = {
  scenarios: {
    [PERFIL]: {
      executor: 'ramping-arrival-rate', startRate: 1, timeUnit: '1s',
      preAllocatedVUs: 100, maxVUs: 500, stages: ETAPAS[PERFIL], gracefulStop: '30s',
    },
  },
  thresholds: {                                   // SLO de la API de pedidos (Tarea 1)
    http_req_duration: ['p(95)<400'],
    http_req_failed: ['rate<0.001'],
  },
  systemTags: ['status', 'scenario'],
  summaryTrendStats: ['avg', 'med', 'p(95)', 'p(99)', 'max'],
  setupTimeout: '60s',
};

// Un solo token para toda la prueba (cliente pruebas-carga: 90 min de vigencia, rol cliente-corporativo)
export function setup() {
  const r = http.post('https://auth.logiandes.local/realms/logiandes/protocol/openid-connect/token', {
    grant_type: 'client_credentials', client_id: 'pruebas-carga', client_secret: __ENV.SECRETO,
  });
  if (r.status !== 200) fail(`sin token: ${r.status} ${r.body}`);
  return { token: r.json('access_token') };
}

const CIUDADES = ['Quito', 'Guayaquil', 'Cuenca', 'Ambato', 'Manta', 'Loja', 'Machala'];
const azar = (a) => a[Math.floor(Math.random() * a.length)];
const entre = (a, b) => a + Math.random() * (b - a);

// Misma mezcla que la Tarea 5: ~5 % sin cupo de crédito y ~10 % sin vehículo (compensación de la SAGA)
function pedidoAleatorio() {
  return {
    cliente: `cliente-${Math.floor(entre(1, 200))}`, origen: azar(CIUDADES), destino: azar(CIUDADES),
    peso_kg: Math.round(Math.random() < 0.10 ? entre(8100, 12000) : entre(10, 7900)),
    valor: Math.round(Math.random() < 0.05 ? entre(20100, 40000) : entre(50, 19900)),
  };
}

export default function (datos) {
  const r = http.post('https://api.logiandes.local/api/pedidos', JSON.stringify(pedidoAleatorio()), {
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${datos.token}` }, timeout: '15s',
  });
  check(r, { creado: (x) => x.status === 201 });
  // Identificador de cada pedido CONFIRMADO al cliente: después se comprueba que ninguno se haya perdido
  if (__ENV.ACK && r.status === 201) console.log(`ACK ${r.json('pedido_id')}`);
}
