"""Generate the Spanish report from validated CSVs, without invented results."""
from pathlib import Path
import csv, json, html, statistics
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Image, Table, TableStyle, PageBreak
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont

ROOT=Path(__file__).resolve().parents[3]
OUT=ROOT/'experiments/gurobi-rcpp/multiobjective-results'
DEST=ROOT/'output/pdf';DEST.mkdir(parents=True,exist_ok=True)
def read(name):
    with (OUT/name).open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def num(row,key):return float(row[key])
metrics=json.loads((OUT/'metrics.json').read_text(encoding='utf-8'))
summary=read('summary.csv');audit=read('backend-audit.csv');lex=read('lexicographic-reference.csv')
meseta=read('meseta-summary.csv')
recheck=json.loads((OUT/'timing-recheck.json').read_text(encoding='utf-8'))
anomalies=read('timing-anomalies.csv')
labels={'flow':'Flujo','callbacks':'Callbacks','callbacks_heuristic':'Callbacks + heurística'}
for name,file in [('Report','arial.ttf'),('ReportBold','arialbd.ttf')]:
    pdfmetrics.registerFont(TTFont(name,str(Path('C:/Windows/Fonts')/file)))
pdfmetrics.registerFontFamily('Report',normal='Report',bold='ReportBold')
styles=getSampleStyleSheet()
styles.add(ParagraphStyle(name='Cover',fontName='ReportBold',fontSize=27,leading=32,textColor=colors.HexColor('#163d42'),spaceAfter=16))
styles.add(ParagraphStyle(name='Heading',fontName='ReportBold',fontSize=19,leading=24,textColor=colors.HexColor('#163d42'),spaceAfter=12))
styles.add(ParagraphStyle(name='Text',fontName='Report',fontSize=10,leading=14,spaceAfter=9))
styles.add(ParagraphStyle(name='Small',fontName='Report',fontSize=8,leading=11,spaceAfter=7,textColor=colors.HexColor('#475467')))
story=[];web=[]
def p(text,style='Text'):
    story.append(Paragraph(text,styles[style]));web.append(f'<p>{text}</p>')
def title(text):p(text,'Heading')
def page():story.append(PageBreak());web.append('<hr>')
def figure(file,caption,width=505):
    from PIL import Image as PILImage
    path=OUT/'figures'/file
    with PILImage.open(path) as im:w,h=im.size
    story.append(Image(str(path),width=width,height=width*h/w));story.append(Spacer(1,7));p(caption,'Small')
    web.append(f'<img src="figures/{html.escape(file)}" alt="{html.escape(caption)}">')
def table(rows,widths=None):
    data=[[Paragraph(html.escape(str(cell)),styles['Small']) for cell in row] for row in rows]
    t=Table(data,colWidths=widths,repeatRows=1,hAlign='LEFT')
    t.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#e5efeb')),('VALIGN',(0,0),(-1,-1),'TOP'),
      ('ROWBACKGROUNDS',(0,1),(-1,-1),[colors.white,colors.HexColor('#f6f8fa')]),
      ('LINEBELOW',(0,0),(-1,0),.5,colors.HexColor('#b8c8c0')),('LEFTPADDING',(0,0),(-1,-1),6),
      ('RIGHTPADDING',(0,0),(-1,-1),6),('TOPPADDING',(0,0),(-1,-1),5),('BOTTOMPADDING',(0,0),(-1,-1),5)]))
    story.append(t);story.append(Spacer(1,10))
    web.append('<table>'+''.join('<tr>'+''.join(f'<td>{html.escape(str(c))}</td>' for c in row)+'</tr>' for row in rows)+'</table>')
def srow(case,method):return next(r for r in summary if r['case']==case and r['method']==method)

p('Multiscape<br/>Coste, carbono y conectividad','Cover')
p('Experimento multiobjetivo con flujo, callbacks y arranque heurístico. 2 de diciembre de 2026.','Small')
p('<b>Recomendación:</b> mantener el modelo completo en MILP y recorrer los objetivos mediante epsilon-constraint. En los casos de 64 unidades, los callbacks alcanzan el mismo coste óptimo que flujo con menos tiempo. La heurística fija de dos segundos no mejora ese coste y añade trabajo en casos fáciles.')
p(f'La comparación final del bloque controlado contiene <b>{metrics["runs"]} ejecuciones</b>, todas con planes válidos y coste óptimo demostrado. El recorte de Meseta añade 27 comparaciones con especies, cuatro acciones y CARBON del conjunto original. Se conservan también la primera pasada y las 45 repeticiones del bloque 70%, motivadas por dos desbordamientos del límite temporal.')
rows=[['Caso / metas','Método','Tiempo total mediano','Costes óptimos']]
for case,label in [('sim64_t30','64 PU / 30%'),('sim64_t70','64 PU / 70%')]:
    for method in labels:
        r=srow(case,method)
        rows.append([label,labels[method],f'{num(r,"median_total_seconds"):.2f} s / 5 ε',f'{r["optimal"]}/{r["runs"]}'])
table(rows,[100,155,145,105])
p('Son medianas del tiempo total de cinco subproblemas por semilla, con tres semillas. Cada subproblema dispone de hasta 20 s; el tiempo de construir la formulación, preparar el inicio y generar la heurística está incluido. Compilación, rango común de objetivos y comprobaciones posteriores se contabilizan aparte.','Small')
p('<b>Qué cambia respecto al DP:</b> aquí se conservan simultáneamente las decisiones de acciones, metas, presupuesto y conectividad. El DP de Steiner de la prueba anterior no resuelve este problema completo y no se utiliza como optimizador global en estas pruebas.')

page();title('1. Modelo y comparación')
p('Para cada umbral ε se minimiza coste, sujeto a carbono ≥ ε, metas ecológicas, presupuesto y conectividad estricta. Cada unidad admite como máximo una acción. Una unidad raíz está obligada a seleccionarse y todas las demás seleccionadas deben quedar conectadas con ella por las aristas del grafo.')
table([['Bloque','Datos y restricciones'],
 ['Exacto','6 unidades, 2 acciones; 729 asignaciones enumeradas. Presupuesto 8,5.'],
 ['Sim64','Ejemplo simulado incluido en multiscape: woodland/riparian, protect/restore y sus costes/efectos. Carbono adicional simulado; presupuesto 45.'],
 ['Metas Sim64','Dos escenarios: 30% y 70% del total de referencia de cada hábitat, contabilizados como cantidades posteriores a la acción. No son datos observados de especies.'],
 ['Meseta','Recorte conectado de 100 unidades; CISJUNC y DENMINO con metas locales del 40% del potencial por unidad; CARBON como segundo objetivo; presupuesto 90.'],
 ['Solver','Gurobi nativo 14.0.0, un hilo, semillas 1/2/3, tolerancias 1e-9, gap relativo y absoluto 0.']],[95,410])
figure('inputs.png','Entradas del bloque Sim64. Cada panel tiene su propia escala de color; los valores no se comparan entre paneles. La estrella señala la raíz obligatoria.')
p('Flujo usa una formulación de una mercancía. Callbacks añade lazy constraints en MIPSOL y separadores fraccionarios en MIPNODE, reutilizando la red y considerando hasta 32 destinos. El tercer brazo usa los mismos callbacks y una construcción voraz aleatorizada de planes conectados; Gurobi conserva sus heurísticas internas en los tres brazos.')
p('Los umbrales se recorren de mayor a menor. Cada brazo puede reutilizar únicamente su propia solución anterior. El orden de ejecución de los métodos rota y todas las optimizaciones se ejecutan secuencialmente. El brazo heurístico descuenta sus dos segundos del límite de 20 s.')

page();title('2. Corrección y frontera muestreada')
p(f'La enumeración del caso de seis unidades inspecciona {metrics["tiny_assignments"]} asignaciones: {metrics["tiny_feasible"]} son factibles y {metrics["tiny_front_points"]} pertenecen a la frontera no dominada. Las {metrics["tiny_solver_runs"]} llamadas comparadas coinciden con el coste óptimo independiente de su umbral.')
p('Cada plan devuelto se comprueba de dos formas: residuos de todas las filas, cotas e integridad del modelo; y recálculo desde las tablas originales de acciones, coste, carbono, metas y componentes conexas. También se contrasta cada cota inferior con los mejores planes factibles obtenidos por los demás métodos.')
table([['Auditoría del backend','Estado','Coste','Cota'],
 *[[r['test'].replace('_',' '),r['status'],f'{num(r,"objective"):.3f}',f'{num(r,"bound"):.3f}'] for r in audit]],[220,90,95,100])
p('El plan DP del caso anterior cuesta 203,083. Con Gurobi 14, el plan fijado es factible y óptimo; la reproducción libre de 180 s termina por tiempo con una cota compatible. Esta comprobación evita arrastrar la falsa certificación observada con 12.0.2; no demuestra la ausencia universal de errores de solver.','Small')
figure('pareto.png','Símbolos: soluciones de los tres métodos, incluidas las repeticiones. Gris: frontera completa enumerada del caso pequeño. Negro: puntos refinados lexicográficamente; las líneas solo ayudan a leer y no representan soluciones intermedias factibles.')
p(f'Hay empates: dos planes pueden tener el mismo coste y distinto carbono. Por eso se realizaron {metrics["lexicographic_runs"]} refinamientos comunes: fijar el coste óptimo y maximizar carbono. Los {metrics["lexicographic_proved"]} se certificaron. Esta fase posterior está fuera de los tiempos comparados y produce puntos Pareto del muestreo; no enumera toda la frontera de 64 unidades.')

page();title('3. Tiempo, calidad y arranques')
figure('performance.png','El exceso de coste se mide respecto al mejor plan observado para el mismo caso y umbral. En este bloque todos los costes coinciden con óptimos certificados; el exceso es cero.')
for case,label in [('sim64_t30','metas del 30%'),('sim64_t70','metas del 70%')]:
    f=srow(case,'flow');c=srow(case,'callbacks');h=srow(case,'callbacks_heuristic')
    p(f'Con {label}, el recorrido de cinco ε tarda una mediana de <b>{num(f,"median_total_seconds"):.2f} s con flujo, {num(c,"median_total_seconds"):.2f} s con callbacks y {num(h,"median_total_seconds"):.2f} s con callbacks + heurística</b>. Los tres obtienen el mismo coste óptimo en las 15 ejecuciones del escenario.')
p('La interpretación es concreta: en estos ejemplos los subproblemas se resuelven lo bastante rápido como para que invertir dos segundos en cada inicio resulte caro. No hay evidencia aquí de que una heurística externa deba activarse siempre. Eso no contradice su utilidad en los problemas de conectividad mucho mayores de las pruebas anteriores.')
p('La construcción heurística nunca llama a Gurobi. Parte de la raíz, añade acciones en unidades vecinas, prueba cambios de acción y elimina unidades prescindibles. Toda propuesta se verifica con las metas, presupuesto y conectividad antes de usarla como inicio. Puede fracasar y no aporta cotas ni garantías de optimalidad.')
p('No se ajustaron parámetros para favorecer al brazo ganador después de observar estos tiempos. Son tres repeticiones en un mismo equipo, no un estudio de escalabilidad. La comparación no incluye prioritizr: este bloque exige decisiones de acciones y dos objetivos del mismo modelo multiscape; su auditoría de conectividad anterior permanece separada.','Small')

page();title('4. Incidencia del límite temporal')
p('La primera pasada no terminó toda dentro del presupuesto nominal: dos ejecuciones del escenario 70% devolvieron TIME_LIMIT tras sobrepasarlo ampliamente. Se conservan sus estados, planes y relojes originales. No se atribuye el incidente a suspensión del equipo ni a un defecto del solver porque la causa no está confirmada.')
table([['Primera pasada','Semilla / ε','Tiempo real','Estado'],
 *[[labels[r['method']],f'{r["seed"]} / {float(r["epsilon"]):.2f}',f'{float(r["wall_seconds"]):.2f} s',r['status']] for r in anomalies]], [175,115,105,110])
p(f'La primera pasada tuvo {recheck["initial_optimal"]}/{recheck["initial_runs"]} estados OPTIMAL. Para comprobar la reproducibilidad se repitieron <b>las 45 ejecuciones completas del escenario 70%</b>, con los mismos métodos, semillas, umbrales y parámetros. En esa repetición hubo {recheck["recheck_optimal"]}/{recheck["recheck_runs"]} óptimos y el máximo tiempo real fue {recheck["recheck_max_wall_seconds"]:.2f} s; no reaparecieron los desbordamientos.')
p('Las tablas y figuras de la comparación final usan el bloque 70% repetido entero y mantienen el resto de la primera pasada. No se eligieron las mejores ejecuciones sueltas. initial-runs.csv y recheck-runs.csv permiten examinar las dos pasadas; timing_pass y source_id identifican el origen de cada fila final.')
p('La documentación oficial advierte de que Runtime puede superar TimeLimit porque la parada no tiene por qué ser inmediata. Esa advertencia no explica por sí sola los dos excesos observados. Por ello, el presupuesto de 20 s se describe como una solicitud al solver: este experimento no demuestra un límite duro de tiempo real.')
p('Referencia: <a href="https://docs.gurobi.com/projects/optimizer/en/current/reference/parameters.html#timelimit">Gurobi: parámetro TimeLimit</a>.','Small')
p('Para un servicio con plazo estricto, haría falta controlar el proceso desde fuera y conservar una solución factible de respaldo. Antes de extraer conclusiones de rendimiento para producción, investigaría los dos casos guardados en un entorno de ejecución estable. No se ha implementado aquí ese control externo.')

page();title('5. Cómo cambian las acciones')
figure('action-maps.png','Planes del brazo callbacks + heurística, semilla 1: carbono mínimo, intermedio y alto. Azul: protect; verde: restore; gris: no seleccionado. Estrella: raíz obligatoria. Son planes factibles del experimento cronometrado, antes del refinamiento lexicográfico.',width=505)
p('Cada mapa conserva una sola componente conexa. Aumentar el umbral de carbono puede incorporar unidades, cambiar acciones o ambas cosas. Las dos metas ecológicas y el presupuesto siguen siendo restricciones duras durante todo el recorrido.')
p('La conectividad impuesta es la de las unidades seleccionadas, no una conectividad separada por acción o por especie. Tampoco se incorporan buffers, interacciones entre acciones concurrentes ni restricciones temporales. Esos supuestos deben conservarse al interpretar las diferencias entre mapas.','Small')

page();title('6. Comprobación con datos de Meseta')
p('Se selecciona un recorte conectado de 100 unidades mediante una búsqueda en anchura sobre la relación espacial suministrada. La raíz es la unidad más próxima al centro de la región entre las que presentan ambas especies. Se conservan las acciones Afforestation, BAU, FarmReturn y Firesmart, sus costes, resultados y geometrías.')
p('<b>Unidades originales:</b> CARBON es un resultado binario de servicio y los costes son penalizaciones de selección; no se interpretan como toneladas ni euros. La referencia de representación es cero fuera de las asignaciones seleccionadas. Las metas locales del 40% y el presupuesto 90 son decisiones experimentales nuevas; no reproducen los objetivos del artículo completo.')
rows=[['Método','Válidos','Óptimos','Mediana total / 3 ε','Gap mediano']]
for r in meseta:
    rows.append([labels[r['method']],f'{r["valid"]}/{r["runs"]}',f'{r["optimal"]}/{r["runs"]}',f'{num(r,"median_total_seconds"):.2f} s',f'{num(r,"median_gap_percent"):.2f}%'])
table(rows,[150,65,65,135,90])
figure('meseta.png','Meseta: coste frente a CARBON para los tres umbrales y mapas de soluciones factibles del brazo callbacks, semilla 1. Los colores identifican acciones; el contorno rojo señala la raíz. Los tiempos se comparan solo dentro de este bloque.')
p('El anclaje barato requiere resolver sus empates: un plan de coste 83,9 tenía CARBON 27, mientras que el refinamiento alcanza 39 sin coste adicional. De ahí los umbrales 39, 41,5 y 44: sus costes óptimos son 83,9, 87,2 y 89,4. El sondeo inicial se conserva aparte y no se incluye en estas estadísticas.','Small')
p('Es una validación sobre un recorte y dos especies del conjunto adaptado de 155 features. No permite extrapolar tiempos a las 11.109 unidades ni a las 155 metas simultáneas. Se conservan el listado de unidades del recorte, las decisiones, resultados y comprobaciones para poder reproducirlo.','Small')

page();title('7. Qué incorporaría a multiscape')
p('<b>Primero:</b> una vía epsilon-constraint que mantenga el modelo lineal completo y pueda usar la conectividad por callbacks. Tras certificar el coste de cada ε, maximizar el segundo objetivo con ese coste fijo evita devolver empates dominados.')
p('<b>Segundo:</b> reutilizar los inicios factibles entre ε y activar una heurística externa según la dificultad observada. Este experimento desaconseja gastar siempre dos segundos por adelantado. Conviene conservar un modo sin heurística para problemas pequeños y comparar presupuestos completos al estudiar casos difíciles.')
p('<b>Tercero:</b> conservar flujo como formulación de referencia y como alternativa. Los callbacks reducen tiempos en este bloque; la decisión final debe contrastarse con instancias mayores, objetivos reales adicionales y restricciones concurrentes. Una mejora sobre pocos recortes no justifica retirar flujo.')
p('<b>DP:</b> reservarlo para un subproblema bien definido de conectar pocos terminales con costes positivos. Si se usa para reparar una selección de acciones, las unidades añadidas pueden cambiar el coste y la factibilidad del modelo completo, que hay que volver a comprobar. Aquí no se ha probado ese híbrido DP: la heurística utilizada es voraz y el optimizador final es MILP.')
p('<b>Alcance de integración:</b> todo permanece en scripts experimentales y en el puente Rcpp de la rama de pruebas. No se ha sustituido el solver público de multiscape ni se ha modificado su comportamiento por defecto.')
p('Reproducción: multiobjective/setup.R, audit.R, run.R, polish.R, meseta.R, analyse.R y analyse-meseta.R. Resultados: runs.csv, validated-runs.csv, meseta-runs.csv, summary.csv, meseta-summary.csv, lexicographic-reference.csv y figuras. La compilación usa la cabecera y DLL 14.0.0 verificadas, no el solver 12 cargado por el paquete R.','Small')

def footer(canvas,doc):
    canvas.setStrokeColor(colors.HexColor('#d9e3df'));canvas.line(44,40,551,40)
    canvas.setFont('Report',8);canvas.setFillColor(colors.HexColor('#52615c'))
    canvas.drawString(44,27,'Multiscape | Prueba multiobjetivo | 02-12-2026')
    canvas.drawRightString(551,27,str(doc.page))
pdf=DEST/'multiscape-multiobjetivo-callbacks-informe.pdf'
SimpleDocTemplate(str(pdf),pagesize=(595.28,841.89),leftMargin=44,rightMargin=44,topMargin=43,bottomMargin=54).build(story,onFirstPage=footer,onLaterPages=footer)
css='body{max-width:1080px;margin:40px auto;font:17px/1.6 Arial;color:#243b35;padding:0 24px}img{width:100%;height:auto}table{border-collapse:collapse;width:100%;font-size:15px}td{padding:10px;border-bottom:1px solid #dce5e0}tr:first-child{background:#e5efeb;font-weight:bold}hr{margin:45px 0;border:0;border-top:1px solid #d9e3df}'
(OUT/'informe.html').write_text('<!doctype html><html lang="es"><meta charset="utf-8"><title>Multiscape: multiobjetivo y callbacks</title><style>'+css+'</style><body>'+''.join(web)+'</body></html>',encoding='utf-8')
print(pdf)
