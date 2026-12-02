# Meseta: escalabilidad, muchas especies y recorrido multiobjetivo

Estudio experimental sobre `load_meseta()`, separado de los ensayos anteriores
de prioritizr. No cambia el solver público de multiscape.

## Resultado de esta ejecución

Se completaron 429 llamadas comparadas y 63 planes adicionales validados
independientemente. Las cuatro políticas exploratorias pasaron 28 pruebas
contra enumeración; se añadieron 12 llamadas de piloto y seis LP diagnósticos.

Coste mediano en ε = 0, tres semillas y 30 s nominales por llamada:

| Caso | Flujo | MIPSOL | MIPSOL + MIPNODE |
| --- | ---: | ---: | ---: |
| 500 unidades / 30 especies | 433,0 | 509,0 | 461,5 |
| 1.500 / 30 | 1.301,2 | 1.524,3 | 1.622,3 |
| 3.000 / 60 | 4.151,1 | 4.499,0 | 4.803,8 |

La heurística reduce esos tres últimos costes medianos a 3.532,3, 3.708,4
y 3.756,3. A 120 s, flujo alcanza 2.678,5 y gap propio 1,25% en el caso
3.000/60, semilla 1: sigue sin certificar optimalidad. Los controles nuevos
de destinos, caché e identidad no producen una mejora uniforme. Estos recortes
no justifican sustituir flujo por callbacks de forma general.

El informe de 12 páginas contiene tiempos, cotas, mapas y limitaciones.
`artifact-verification.json` registra comprobaciones y hashes; los hashes de
texto normalizan CRLF a LF para que sean portables entre checkouts de Git.

## Protocolo

`protocol.json` fija el diseño y los criterios antes de los resultados del
experimento principal:

- 100, 500 y 1.500 unidades cruzadas con 2, 10 y 30 especies: nueve escenarios.
- Un escenario adicional de 3.000 unidades y 60 especies.
- Cuatro acciones excluyentes: Afforestation, BAU, FarmReturn y Firesmart.
- Conectividad estricta de la unión de las unidades seleccionadas, con raíz fija.
- Tres ε, tres semillas y 30 s nominales por llamada.
- Flujo exacto, lazy constraints en MIPSOL y lazy + cortes fraccionarios en
  MIPNODE (32 destinos, reutilizando la red).
- Reutilización del plan propio del ε anterior en el diseño principal.

El rango estudiado es `0`, `ceiling(0.9 * carbono_inicio)` y
`carbono_inicio`, en orden descendente. No se afirma que cubra el máximo
global de carbono ni que enumere una frontera Pareto completa.

## Datos y garantía de factibilidad

Los recortes se construyen por BFS sobre las aristas originales y están
anidados. La raíz (ID externo 5586 en esta versión de los datos) es la unidad
más próxima al centro de la región entre las que tienen CISJUNC y DENMINO bajo
BAU. Los IDs se ordenan y se verifica su igualdad con los del modelo compilado.

Las especies se seleccionan mediante un catálogo determinista de códigos de
especies disponibles, con CISJUNC/DENMINO como dos primeras, y no por tiempos
de solver. Los catálogos de 2/10/30 especies están anidados. Se excluyen los
indicadores de tres letras y los servicios finales del catálogo al seleccionar
especies. CARBON es el feature original de servicio.

El mismo plan inicial para todos los métodos asigna BAU a la primera mitad
conectada del recorte BFS. Por especie, la meta es
`min(0.4 * BAU_en_recorte, 0.8 * BAU_en_inicio)`. El presupuesto es 105% del
coste de ese plan. Así se dispone de una solución factible conocida incluso
si la optimización no encuentra o no certifica una mejora en el tiempo dado.
Las metas limitadas por este criterio se cuentan en `cases.csv` y se publican
individualmente. No son las metas del artículo completo.

CARBON es binario y los costes son penalizaciones originales, incluyendo el
coste de unidad. No se interpretan como toneladas o euros. La referencia
acreditada fuera de las asignaciones seleccionadas es cero, conforme a la
procedencia del conjunto adaptado; los efectos aportan los resultados.

## Controles

1. **Principal:** 270 llamadas (10 casos × 3 métodos × 3 ε × 3 semillas).
2. **Sin transferencia:** 54 llamadas, en 1.500/30 y 3.000/60. Conserva el
   mismo inicio factible común, pero no reutiliza el plan del ε anterior.
   No significa resolver sin ningún inicio.
3. **MIPNODE solo en raíz:** 18 llamadas en esos dos casos. MIPSOL se mantiene
   activo en todos los candidatos enteros.
4. **Heurística adaptativa y controles equivalentes:** el piloto de 15 s
   selecciona hasta tres casos si algún método deja de ser óptimo o tarda
   más de 8 s. En los tres casos elegidos se comparan las mismas políticas
   sobre flujo, lazy y MIPNODE: 81 llamadas.
5. **Sensibilidad a 120 s:** seis llamadas adicionales, ε = 0 y semilla 1
   en 1.500/30 y 3.000/60. Recuperan exactamente el mismo inicio de la llamada
   principal de 30 s, sin conocer el plan final de esa llamada.

Total previsto: **429 llamadas comparadas**, más 12 del piloto. Las reglas
de selección del piloto y la sensibilidad temporal se declararon antes de
observar los resultados principales de los casos grandes.

Tras observar dos excesos del límite en n500_s10, semilla 3, se añadió una
sensibilidad temporal separada: repetir hasta dos familias caso/fase/semilla
con los mayores ratios de exceso, incluyendo todos sus métodos y puntos ε.
No sustituye ni selecciona los resultados principales; conserva ambas pasadas
y mide también CPU del proceso. Se ejecuta con `timing-recheck.R` después
de `long-budget.R`, y no se presume la causa de los excesos.

### Exploración posterior de la selección de destinos

Al inspeccionar el separador durante las llamadas de 1.500 unidades se observó
que el límite de 32 destinos ordenados por valor fraccionario conserva los
índices en los empates. Se añadió una prueba **exploratoria**, fuera de las
429 llamadas principales: 36 llamadas pareadas en un diseño 2 × 2, cruzando
32 destinos originales/repartidos por distancia ponderada con una caché
opcional que evita reenviar cortes fraccionarios exactamente idénticos.

`setup-diverse.R` genera una unidad C++ separada a partir del puente y
`diverse-targets.h`; no modifica `bridge.cpp`. Solo cambia la selección de
destinos, no la validez de los separadores ni la comprobación MIPSOL. La
política original se repite en el mismo backend experimental. Casos 500/30,
1.500/30 y 3.000/60, ε = 0, semillas 1/2/3 y presupuesto 30 s, con exactamente
el mismo inicio procedente del ε anterior de la prueba principal. La caché
identifica destino y separador; solo afecta a cortes fraccionarios, nunca
omite la comprobación MIPSOL. Como Gurobi puede descartar un corte, evitar
reenviarlo podría también debilitar la relajación: se evalúa, no se presupone
una mejora. Hay pruebas de la selección en un camino y 28 llamadas de
corrección contra la enumeración del caso pequeño (7 umbrales por política). No se presenta como un nuevo
recorrido completo de Pareto ni como una comparación preregistrada.

### Control exploratorio de la identidad de selección

Al revisar los enlaces del modelo durante el caso de 3.000/60 se añadió un
control de `w_i = sum_a x_ia`. Es válido bajo la cardinalidad máxima de una
acción y los enlaces existentes, pero puede reforzar la relajación lineal.
`reinforce-study.R` verifica las filas de cardinalidad y compara los tres
métodos con la igualdad en 500/30, 1.500/30 y 3.000/60, ε = 0, semilla 1,
30 s y los mismos inicios de la prueba principal: nueve llamadas adicionales.
También compara seis LP de las matrices de negocio sin conectividad,
relajando todas las variables desde la entrada; no los confunde con cotas
raíz después del presolve entero de Gurobi. No cambia el compilador público.

La heurística mejora un plan ya factible: prueba acciones más baratas y
remociones de unidades que mantienen metas, carbono y conectividad. Usa
todos los features y no llama a un solver ni a DP. Dispone de hasta 2 s,
descontados del presupuesto total. Se activa al principio en los casos
elegidos por el piloto y posteriormente si la llamada anterior del propio
brazo no fue óptima, tardó más de 10 s o dejó gap mayor del 2%.

Las heurísticas internas de Gurobi permanecen activas en todos los métodos.
Los flujos iniciales se construyen completamente sobre un árbol, se validan
contra la matriz y evitan una diferencia artificial de completado de inicios.

## Tiempo y corrección

Gurobi nativo 14.0.0, multiscape 1.4.4, un hilo, semillas 1/2/3, tolerancias
1e-9, gap relativo y absoluto cero. Ejecuciones secuenciales y orden de
métodos rotatorio. El presupuesto incluye construcción del inicio, ε y
heurística; las formulaciones de conectividad se preparan antes del recorrido,
fuera de esos tiempos, al igual que la compilación común y validación posterior. `TimeLimit`
es nominal y los desbordamientos se conservan, no se borran.

Las semillas repiten la búsqueda sobre cada mismo escenario, no son paisajes
independientes. Los rangos de las figuras no son intervalos de confianza.

Cada plan se valida con todas las filas, cotas e integridad y con cálculos de
metas, presupuesto y componentes. La validación posterior vuelve a construir
el grafo desde las aristas originales y los IDs externos, y recalcula los
resultados de acciones desde las tablas originales. Comprueba también que
ninguna cota inferior supere un plan factible conocido para ese ε.

Se distinguen:

- Estado OPTIMAL emitido por la propia llamada.
- Calidad del coste frente al mejor plan observado en comparación y ablaciones.
- Gap con la cota propia.
- Certificación agregada cuando otras variantes exactas cierran la cota.
- Hipervolumen de la frontera muestreada respecto al conjunto observado.

La reutilización entre ε transfiere el plan, no el árbol de búsqueda de
Gurobi: el puente crea el modelo nativo en cada llamada. La memoria recogida
en el resumen es MaxMemUsed de Gurobi, no el RSS total del proceso R.

El conjunto observado no es un oráculo exacto. Los resultados a 120 s forman
parte de esa referencia, pero no se entregan como inicios a las otras llamadas.
El hipervolumen incluye el mismo inicio conocido para todos y usa coste de
referencia 101% de su coste y carbono cero. No se calcula una frontera completa.

## Ejecutar

Usar la misma instalación nativa 14 y compilador descritos en
`../multiobjective/README.md`. Desde la raíz del repositorio:

```powershell
$env:R_LIBS_USER = (Resolve-Path ../gurobi-rcpp-library).Path
$env:GUROBI_HOME = (Resolve-Path ../gurobi14-native).Path
$env:PATH = 'C:/Msys64/ucrt64/bin;C:/Msys64/usr/bin;' + $env:PATH
$env:R_MAKEVARS_USER = Join-Path $PWD 'experiments/gurobi-rcpp/Makevars.local'
$rscript = 'C:/Program Files/R/R-4.4.1/bin/Rscript.exe'
foreach ($script in @('build.R','pilot.R','run.R','long-budget.R','timing-recheck.R',
  'diverse-study.R','reinforce-study.R','analyse.R')) {
  & $rscript --vanilla (Join-Path 'experiments/gurobi-rcpp/meseta-scaling' $script)
  if ($LASTEXITCODE -ne 0) { throw "Falló $script" }
}
```

`run.R` guarda un RDS por llamada, actualiza el CSV después de cada una y puede
continuar una ejecución interrumpida restaurando los planes previos. Los RDS
y logs son locales/ignorados; no contienen ningún resultado que se deba
tratar como certificado sin pasar la validación.

Generar `report.py`, renderizar `qa.py` e inspeccionar todas las páginas.
Python requiere ReportLab, Pillow, pypdf y Poppler en PATH.

Entregables: `../meseta-scaling-results/informe.html`, CSV y figuras;
`../../../output/pdf/multiscape-meseta-escalabilidad-callbacks.pdf`.
Las decisiones, especies, metas y unidades por escenario se publican con el
informe. No se modifican las opciones por defecto del paquete.
