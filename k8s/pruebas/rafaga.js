// Prueba de ráfaga (HTTP flood) desde UNA IP: 200 solicitudes/s durante 30 s.
// Esperado: ~10/s pasan (límite + ráfaga de 20) y el resto recibe 429 al instante; el servicio sigue estable.
// Lo ejecuta seguridad.sh con:  docker run grafana/k6 run - < rafaga.js
import http from 'k6/http';
import { Counter } from 'k6/metrics';

export const options = {
  insecureSkipTLSVerify: true,   // certificado de nuestra CA de laboratorio
  summaryTrendStats: ['avg', 'p(95)', 'max'],
  scenarios: {
    rafaga: {
      executor: 'constant-arrival-rate',
      rate: 200, timeUnit: '1s', duration: '30s',
      preAllocatedVUs: 100, maxVUs: 400,
    },
  },
};

const ok200 = new Counter('respuestas_200');
const limitadas429 = new Counter('respuestas_429');
const otras = new Counter('respuestas_otras');

export default function () {
  const r = http.get('https://api.logiandes.local/api/pedidos', {
    headers: { Authorization: `Bearer ${__ENV.TOKEN}` },
  });
  if (r.status === 200) ok200.add(1);
  else if (r.status === 429) limitadas429.add(1);
  else otras.add(1);
}
