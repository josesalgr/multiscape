# Prioritizr: mismo problema, conectividad nativa y reemplazos exactos

Se instala **prioritizr 9.0.1.2** desde el commit
`e128ed9f0019abfac9187a65116a06870fd11f89`, consultado en GitHub para este ensayo.
No se modifica su código. La formulación C++ de contigüidad no había cambiado
respecto al commit auditado anteriormente; la interfaz R sí actualizó algunas
comprobaciones de matrices simétricas.

## Pregunta y respuesta experimental

La vía `add_contiguity_constraints()` + Gurobi genera una formulación estática
y llama a `gurobi::gurobi(model, params)`. No utiliza separación propia de
conectividad en callbacks MIPSOL/MIPNODE. Las fuentes revisadas son:

- [Interfaz de contigüidad](https://github.com/prioritizr/prioritizr/blob/e128ed9f0019abfac9187a65116a06870fd11f89/R/add_contiguity_constraints.R).
- [Formulación C++](https://github.com/prioritizr/prioritizr/blob/e128ed9f0019abfac9187a65116a06870fd11f89/src/rcpp_apply_contiguity_constraints.cpp).
- [Solver Gurobi](https://github.com/prioritizr/prioritizr/blob/e128ed9f0019abfac9187a65116a06870fd11f89/R/add_gurobi_solver.R).

Sobre el **mismo modelo base compilado por prioritizr**, los callbacks exactos
obtienen los mismos óptimos que flujo y reducen los recorridos de cinco ε
de 9,76 a 3,74 s (Sim64, metas 30%) y de 10,99 a 6,11 s (metas 70%). Son
medianas de tres semillas; no incluyen la compilación común. Meseta es muy
fácil y sus tiempos absolutos son demasiado pequeños para extrapolar mejoras.

## Comprobación de corrección de la contigüidad nativa

El caso tiny6 tiene 729 asignaciones posibles y **296 planes físicamente
conectados y factibles**. Se fijan sus acciones en el modelo compilado y se
comprueba la factibilidad de las variables auxiliares:

| Orden | Admitidos por contigüidad nativa |
|---|---:|
| Original | 69/296 |
| Unidades mezcladas | 74/296 |
| Acciones invertidas | 70/296 |
| Unidades invertidas | 102/296 |

Los datos físicos, costes, metas y acciones se conservan al permutar los
índices. Los reemplazos sin conectividad, con flujo y con callbacks conservan
los 296 planes cada uno: 888 comprobaciones correctas. El audit nativo añade
1.184 llamadas con decisiones fijadas.

La interfaz reduce la adyacencia al triángulo inferior; el código C++ utiliza
también el orden de las zonas al crear arcos entre ellas. La construcción
restringe las orientaciones disponibles. El ejemplo reproducible de seis
unidades contiene un plan conectado de coste 2,65 que es INFEASIBLE con los
índices originales y OPTIMAL con los índices invertidos.

`minimal-public-reproducer.R` reduce aún más el caso: **dos unidades vecinas,
dos zonas y dos features que obligan a asignar A a la primera y B a la segunda**.
Utiliza exclusivamente la API pública de prioritizr, sin extraer matrices ni
usar nuestro puente. Devuelve INFEASIBLE en un orden y OPTIMAL de coste 2 al
invertirlo. Se usa `solve(force = TRUE)` para ejecutar la optimización pese a
la advertencia de calidad de datos del fixture deliberadamente mínimo.
Esta comprobación adicional usa el paquete R Gurobi 12.0.2 instalado; **no se
mezcla con los cronometrajes Gurobi 14**. Sus resultados están en
`../prioritizr-results/public-reproducer.csv`.

Estos resultados se refieren a esta función, versión y configuración. No se
presentan como una auditoría de todas las capacidades de prioritizr ni como
un problema del algoritmo original de Önal y Briers.

## Comparación controlada

Se usan exactamente los casos y umbrales de la prueba multiobjetivo anterior:
tiny6, Sim64 con metas 30% y 70%, y el recorte Meseta100. Cinco métodos:

1. Multiscape + flujo exacto.
2. Multiscape + callbacks exactos.
3. Prioritizr + `add_contiguity_constraints()` nativo.
4. Prioritizr + **reemplazo experimental** de conectividad por flujo exacto.
5. Prioritizr + **reemplazo experimental** por callbacks exactos.

Las acciones se representan como zonas. La unión de las acciones debe formar
una componente: se pasa una matriz **de unos entre todas las zonas**, no la
identidad por defecto que impondría otra restricción por zona. Las metas se
suman entre zonas mediante `add_manual_targets()`. Una feature auxiliar de
valor uno y meta uno conserva las unidades con utilidad de corredor; esa
meta es redundante porque la raíz ya debe seleccionarse. Los costes de unidad
se incorporan al coste de su acción, lo cual es equivalente con como máximo
una acción por unidad.

Los reemplazos exactos añaden indicadores `w_i = sum_a x_ia`. Sobre esos
indicadores se aplica el mismo flujo o callback de los experimentos previos.
El resto del modelo de prioritizr se conserva. El umbral de carbono se añade
como una fila lineal después de compilar en todos los brazos.

**230 llamadas comparadas**, 20 s nominales por llamada, un hilo, semillas
1/2/3 (tiny6: una), ejecución secuencial y orden rotatorio. Cada brazo reutiliza
solo su propio plan anterior. La compilación de los casos y conectividad se
mide en `setup-times.csv` fuera del tiempo de resolución. Se publican también
variables, filas, nodos y residuos.

Todos los modelos compilados se resuelven con **el mismo puente nativo Gurobi
14.0.0**, para controlar la versión del solver. La formulación nativa del
paquete permanece intacta. **No se cronometra la función pública `solve()` de
prioritizr** ni se afirma medir todo su coste de interfaz. Los dos métodos
marcados como reemplazos son prototipos, no opciones disponibles en el paquete.

Las cuatro formulaciones exactas coinciden en los **184 óptimos** comparados.
En las 46 llamadas nativas: 3 costes coincidentes, 31 óptimos de su matriz con
coste superior al del problema deseado y 12 INFEASIBLE pese a existir un plan
para ese problema. Todos los planes efectivamente devueltos se verifican.
No hubo excesos del límite nominal de más de un segundo en este bloque.

No se usan heurísticas externas ni DP. Gurobi conserva sus heurísticas y
cortes internos. CARBON de Meseta es binario y sus costes son penalizaciones;
el carbono adicional de Sim64 es sintético.

## Reproducir

Se reutilizan los inputs RDS locales regenerables con los scripts de
`../multiobjective/README.md`. `setup.R` de ese experimento debe disponer de
la cabecera y DLL Gurobi 14 y de un compilador Rcpp. Instalar la versión
indicada de prioritizr en una biblioteca separada y colocarla primera:

```powershell
$env:R_LIBS_USER = ((Resolve-Path ../prioritizr-current-library).Path + ';' +
  (Resolve-Path ../prioritizr-overnight-library).Path + ';' +
  (Resolve-Path ../gurobi-rcpp-library).Path)
$env:GUROBI_HOME = (Resolve-Path ../gurobi14-native).Path
$env:PATH = 'C:/Msys64/ucrt64/bin;C:/Msys64/usr/bin;' + $env:PATH
$env:R_MAKEVARS_USER = Join-Path $PWD 'experiments/gurobi-rcpp/Makevars.local'
$rscript = 'C:/Program Files/R/R-4.4.1/bin/Rscript.exe'
foreach ($script in @('pilot.R','audit.R','run.R','analyse.R','reproduce.R',
  'minimal-public-reproducer.R')) {
  & $rscript --vanilla (Join-Path 'experiments/gurobi-rcpp/prioritizr-comparison' $script)
  if ($LASTEXITCODE -ne 0) { throw "Falló $script" }
}
```

`reproduce.R` no necesita los inputs locales grandes: utiliza el modelo
tiny6 portable incluido en `tiny-reproducer.rds`, vuelve a compilar mediante
la API de prioritizr y comprueba la dependencia del orden. El reproductor
de dos unidades no necesita ni Rcpp ni nuestro puente.

Generar `report.py`, renderizar con `qa.py` e inspeccionar todas las páginas
antes de aceptar el PDF. Python: ReportLab, Pillow, pypdf; Poppler en PATH.

Resultados: `../prioritizr-results/informe.html` y
`../../../output/pdf/multiscape-prioritizr-callbacks-comparacion.pdf`.
Se versionan los CSV, figuras y reproductor portable; logs, modelos y eventos
de trabajo quedan locales e ignorados. No se abrió ni envió ninguna incidencia
a los autores de prioritizr.
