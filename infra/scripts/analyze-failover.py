#!/usr/bin/env python3
import re, sys
from datetime import datetime
p=sys.argv[1] if len(sys.argv)>1 else 'evidencia-failover.log'
rows=[]
for line in open(p,encoding='utf-8'):
    m=re.search(r'^(\S+).*code=(\d{3}).*time=([0-9.]+).*node=(\S+)',line)
    if m: rows.append((datetime.fromisoformat(m.group(1).replace('Z','+00:00')),int(m.group(2)),float(m.group(3)),m.group(4)))
failed=[r for r in rows if r[1]!=200]
print(f'solicitudes={len(rows)} fallidas={len(failed)} disponibilidad={(1-len(failed)/len(rows))*100:.3f}%' if rows else 'sin datos')
if rows: print(f'latencia_max={max(r[2] for r in rows):.3f}s nodos={sorted(set(r[3] for r in rows))}')
