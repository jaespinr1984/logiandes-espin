"""Imprime  nombre<TAB>ruta  para pedir a Prometheus cada consulta de load/consultas.txt.
Uso: urls.py <inicio> <fin>   (segundos Unix)"""
import sys
from urllib.parse import urlencode

ini, fin = sys.argv[1:3]
for linea in open("load/consultas.txt", encoding="utf-8"):
    if linea.strip() and not linea.startswith("#"):
        nombre, expr = (x.strip() for x in linea.split(" | ", 1))
        print(nombre + "\t/api/v1/query_range?" + urlencode({"query": expr, "start": ini, "end": fin, "step": 5}))
