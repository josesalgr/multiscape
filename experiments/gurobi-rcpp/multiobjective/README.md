# Prueba multiobjetivo: coste, carbono, acciones y conectividad

Experimento aislado en `codex/gurobi-callback-tests`; no modifica el solver
público ni las opciones por defecto de multiscape.

## Qué se resuelve

El compilador de multiscape genera el modelo de acciones, metas, cardinalidad,
coste y presupuesto en R. Se extrae su matriz explícita y el puente Rcpp llama
a la API C de **Gurobi 14.0.0**. El driver experimental añade `carbono >= epsilon`
y recorre los umbrales de mayor a menor, reutilizando el inicio propio de cada
brazo. No utiliza el método multiobjetivo nativo de Gurobi ni reemplaza el
método epsilon público del paquete.

Comparación secuencial, un hilo, con semillas 1/2/3:

1. Flujo de una mercancía.
2. Lazy constraints en MIPSOL y separadores fraccionarios en MIPNODE.
3. Los mismos callbacks y un arranque voraz aleatorizado de dos segundos.

Se solicitan 20 segundos por subproblema, descontando preparación y heurística
del `TimeLimit`. La compilación común, los anclajes del rango y la validación
posterior están fuera de la comparación. El reloj real se conserva: `TimeLimit`
no es una interrupción dura del proceso.

La heurística crece desde la raíz, cambia acciones y elimina unidades
prescindibles. Comprueba el modelo completo antes de entregar un inicio.
**No usa DP ni llama a un solver.** Gurobi mantiene sus heurísticas internas en
los tres brazos. El DP de Steiner anterior sigue siendo un algoritmo para
otro problema, con terminales fijados y costes positivos.

## Casos y unidades

- **tiny6**: seis unidades y dos acciones, con enumeración independiente de
  las `3^6 = 729` asignaciones. Se contrasta el coste óptimo de siete umbrales.
- **Sim64**: `load_sim_multiaction()`, dos hábitats y las dos acciones del
  ejemplo simulado, con metas del 30% y 70% de los totales de referencia.
  Carbono adicional **sintético**, presupuesto 45 y raíz 26. Cinco umbrales,
  desde cero hasta el 95% de un máximo de carbono factible común.
- **Meseta100**: recorte conectado de 100 unidades de `load_meseta()`, cuatro
  estrategias originales, especies CISJUNC/DENMINO y CARBON original.
  Metas nuevas del 40% del potencial local por especie; presupuesto 90,
  incluyendo el coste de unidad original. CARBON es **binario**, los costes
  son **penalizaciones**, no toneladas ni euros. No se reproduce el estudio
  completo de 11.109 unidades y 155 features.

El recorte de Meseta se obtiene por BFS sobre las aristas suministradas,
desde la unidad con ambas especies más próxima al centro de la región.
Antes de construir el grafo se ordenan sus IDs y se exige igualdad con los
IDs internos del modelo. La validación posterior reconstruye de nuevo el
grafo desde las aristas y los IDs externos del conjunto original.

El extremo barato del rango de Meseta se refina lexicográficamente. Un plan
arbitrario de coste mínimo tenía CARBON 27, pero se puede alcanzar 39 con
el mismo coste 83,9. El máximo con presupuesto es 44. Por tanto los umbrales
finales son 44, 41,5 y 39. `meseta-initial-range-runs.csv` conserva los sondeos
anteriores con umbrales menos informativos; no se mezclan en las estadísticas.
Los ensayos preliminares con índices sin alinear fueron rechazados y solo
se conservan localmente, fuera de los resultados aceptados.

## Corrección y tiempos anómalos

Cada plan se valida con todas las filas, cotas e integridad y mediante cálculo
independiente de acciones, cantidades posteriores a la acción, coste,
carbono y componentes conexas. Los coeficientes del objetivo CARBON y de las
metas se contrastan con compilaciones públicas separadas y tablas de entrada.
Meseta tiene además una comprobación contra las tablas y aristas originales.

`audit.R` comprueba el plan DP independiente de coste 203,083 y reproduce durante
180 segundos el caso que produjo una certificación falsa en Gurobi 12.0.2.
El backend 14 acepta el plan y devuelve TIME_LIMIT con una cota compatible.
`backend-reproducer.rds` contiene únicamente el modelo sintético portable,
sin información de licencia; no necesita los RDS privados de la sesión previa.

En la primera pasada, dos llamadas del escenario 70% finalizaron por tiempo
tras aproximadamente 230 y 1.443 segundos de solver, pese al límite nominal.
Se conservan en `initial-runs.csv` y `timing-anomalies.csv`. Su causa no está
confirmada. Se repitió **todo el escenario 70%**, con todos los métodos y
semillas; `recheck-runs.csv` conserva esa segunda pasada. `merge-recheck.R`
prepara la comparación final usando el bloque completo repetido y manteniendo
la procedencia de cada fila, nunca eligiendo resultados individuales.
`timing-recheck.json` recoge ambos pases y sus incidencias.

La documentación de Gurobi indica que `Runtime` puede exceder `TimeLimit`:
<https://docs.gurobi.com/projects/optimizer/en/current/reference/parameters.html#timelimit>.
Esto no explica por sí solo la magnitud de los dos desbordamientos observados.

Después de los cronometrajes se fija el coste óptimo y se maximiza carbono en
cada umbral de tiny6/Sim64. `lexicographic-reference.csv` recoge esos 17
refinamientos comunes, fuera de los tiempos comparados. Son puntos Pareto del
muestreo; únicamente tiny6 tiene una frontera completa enumerada.

## Reproducir

Desde la raíz del repositorio, con R 4.4.1, Rcpp, Matrix, multiscape 1.4.4,
igraph, sf, jsonlite, gurobi y prioritizr instalados. Las dos últimas
dependencias las carga el helper reutilizado, pero el solver R 12 no se usa
para estas optimizaciones y no se compara prioritizr en este bloque.

Configurar `GUROBI_HOME` hacia una cabecera `gurobi_c.h` **14.0.0** y la DLL
Windows `gurobi140.dll`, con licencia válida. El ensayo local utilizó la
cabecera oficial del SDK 14 y la DLL Windows del paquete oficial 14. No se
redistribuyen los binarios de Gurobi. `setup.R` copia la unidad de compilación
y su cabecera auxiliar a un temporal sin espacios para evitar un problema
de dependencias de GNU make bajo OneDrive. Comprueba `GRBversion()` al cargar.

```powershell
$env:R_LIBS_USER = (Resolve-Path ../gurobi-rcpp-library).Path
$env:GUROBI_HOME = (Resolve-Path ../gurobi14-native).Path
$env:PATH = 'C:/Msys64/ucrt64/bin;C:/Msys64/usr/bin;' + $env:PATH
$env:R_MAKEVARS_USER = Join-Path $PWD 'experiments/gurobi-rcpp/Makevars.local'
$rscript = 'C:/Program Files/R/R-4.4.1/bin/Rscript.exe'
$env:MULTISCAPE_CASE_FILTER = ''
$env:MULTISCAPE_RUN_PREFIX = ''
foreach ($script in @('audit.R','run.R','polish.R','meseta.R')) {
  & $rscript --vanilla (Join-Path 'experiments/gurobi-rcpp/multiobjective' $script)
  if ($LASTEXITCODE -ne 0) { throw "Falló $script" }
}
```

Para repetir el escenario afectado, preservar primero `runs.csv` y su RDS
como `initial-runs.csv` e `initial-runs.local.rds`, y ejecutar:

```powershell
$env:MULTISCAPE_CASE_FILTER = 'sim64_t70'
$env:MULTISCAPE_RUN_PREFIX = 'recheck-'
& $rscript --vanilla experiments/gurobi-rcpp/multiobjective/run.R
& $rscript --vanilla experiments/gurobi-rcpp/multiobjective/merge-recheck.R
$env:MULTISCAPE_CASE_FILTER = ''
$env:MULTISCAPE_RUN_PREFIX = ''
```

Después ejecutar `analyse.R`, `analyse-meseta.R`, `report.py` y `qa.py`.
Python requiere ReportLab, Pillow y pypdf; Poppler debe estar en PATH.
Inspeccionar los PNG de todas las páginas generados por `qa.py` antes de
aceptar la maquetación. Los RDS de trabajo y los logs están ignorados; los
CSV, figuras, informe y reproductor portable sí se versionan.

## Entregables

- `../multiobjective-results/informe.html`.
- `../../../output/pdf/multiscape-multiobjetivo-callbacks-informe.pdf`.
- CSV originales, comparación validada, resumen, puntos lexicográficos,
  decisiones de los mapas y cinco figuras PNG.

La evidencia de este experimento favorece callbacks sin heurística externa
fija para los casos fáciles. No demuestra una mejora universal, ni la
escalabilidad a todas las restricciones de producción, ni un DP multiobjetivo.
