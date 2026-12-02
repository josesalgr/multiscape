"""Build the scaling report from completed, independently validated experiments."""
from pathlib import Path
import csv,json,html,statistics
from reportlab.platypus import SimpleDocTemplate,Paragraph,Spacer,Image,Table,TableStyle,PageBreak
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet,ParagraphStyle
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from PIL import Image as PILImage
root=Path(__file__).resolve().parents[3];out=root/'experiments/gurobi-rcpp/meseta-scaling-results'
def read(name):
 with (out/name).open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
metrics=json.loads((out/'metrics.json').read_text());summary=read('summary.csv');cases=read('cases.csv')
diverse=read('diverse-summary.csv')
reinforced=read('reinforced-study.csv');selection_lp=read('selection-LP.csv')
data=read('validated-runs.csv');quality=read('sampled-front-quality.csv')
def rows(case,phase='main'):return [r for r in summary if r['case']==case and r['phase']==phase]
def get(case,method,phase='main'):return next(r for r in rows(case,phase) if r['method']==method)
def number(r,key):return float(r[key])
def hv(case,method):return statistics.median(float(r['pooled_hv_percent']) for r in quality if r['case']==case and r['phase']=='main' and r['method']==method)
def median_cost(case,method,phase='main'):
 return statistics.median(float(r['cost']) for r in data if r['case']==case and r['phase']==phase and r['method']==method and float(r['epsilon'])==0)
labels={'flow':'Flujo','lazy':'MIPSOL','fractional':'MIPSOL + MIPNODE','fractional_root':'MIPNODE solo raíz',
 'adaptive_flow':'Flujo + heurística','adaptive_lazy':'MIPSOL + heurística','adaptive':'MIPNODE + heurística'}
for name,file in [('Text','arial.ttf'),('Bold','arialbd.ttf')]:pdfmetrics.registerFont(TTFont(name,str(Path('C:/Windows/Fonts')/file)))
pdfmetrics.registerFontFamily('Text',normal='Text',bold='Bold')
styles=getSampleStyleSheet()
styles.add(ParagraphStyle(name='Cover',fontName='Bold',fontSize=26,leading=32,textColor=colors.HexColor('#163d42'),spaceAfter=15))
styles.add(ParagraphStyle(name='Head',fontName='Bold',fontSize=19,leading=24,textColor=colors.HexColor('#163d42'),spaceAfter=12))
styles.add(ParagraphStyle(name='Text',fontName='Text',fontSize=10,leading=14,spaceAfter=9))
styles.add(ParagraphStyle(name='Small',fontName='Text',fontSize=8,leading=11,spaceAfter=7,textColor=colors.HexColor('#475467')))
story=[];web=[]
def p(s,style='Text'):story.append(Paragraph(s,styles[style]));web.append(f'<p>{s}</p>')
def title(s):p(s,'Head')
def page():story.append(PageBreak());web.append('<hr>')
def table(rows,widths):
 t=Table([[Paragraph(html.escape(str(c)),styles['Small']) for c in r] for r in rows],colWidths=widths,repeatRows=1,hAlign='LEFT')
 t.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#e5efeb')),('ROWBACKGROUNDS',(0,1),(-1,-1),[colors.white,colors.HexColor('#f6f8fa')]),('VALIGN',(0,0),(-1,-1),'TOP'),('TOPPADDING',(0,0),(-1,-1),5),('BOTTOMPADDING',(0,0),(-1,-1),5)]))
 story.extend([t,Spacer(1,10)])
 web.append('<table>'+''.join('<tr>'+''.join(f'<td>{html.escape(str(c))}</td>' for c in r)+'</tr>' for r in rows)+'</table>')
def fig(file,caption):
 path=out/'figures'/file
 with PILImage.open(path) as im:w,h=im.size
 story.extend([Image(str(path),width=505,height=505*h/w),Spacer(1,7)]);p(caption,'Small')
 web.append(f'<img src="figures/{file}" alt="{html.escape(caption)}">')

p('Meseta a mayor escala<br/>Cuándo ayudan los callbacks','Cover')
p('Flujo, lazy constraints, cortes fraccionarios, reutilización y heurística. 2 de diciembre de 2026.','Small')
p('Se amplía el experimento a 100, 500 y 1.500 unidades con 2, 10 y 30 especies, y a un caso de 3.000 unidades con 60 especies. Todos usan cuatro acciones y las mismas restricciones duras dentro de cada escenario. La comparación separa encontrar un plan, mejorar su coste y demostrar optimalidad.')
p(f'<b>{metrics["runs"]} llamadas comparadas y verificadas</b>, de ellas {metrics["main_runs"]} en el diseño principal. Gurobi devuelve OPTIMAL en {metrics["solver_optimal"]} y TIME_LIMIT en {metrics["time_limits"]}. Al combinar cotas válidas de todas las variantes, {metrics["externally_certified"]} planes quedan certificados por el conjunto del experimento.')
p('Se añaden 36 llamadas exploratorias para estudiar destinos y reenvío de cortes fraccionarios, además de las repeticiones diagnósticas de tiempo. No se mezclan en las medianas principales.','Small')
p('Un control adicional de nueve llamadas comprueba la identidad selección = suma de acciones, válida bajo la cardinalidad máxima de uno, sin cambiar los planes enteros permitidos.','Small')
table([['30 especies','Método','Tiempo total mediano','Gap propio en ε = 0'],
 *[[case,labels[m],f'{number(get(case,m),"median_total_seconds"):.1f} s',f'{number(get(case,m),"epsilon0_gap_percent"):.2f}%'] for case in ('n100_s30','n500_s30','n1500_s30') for m in ('flow','lazy','fractional')]], [110,150,125,120])
p('Tiempo total: recorrido de tres ε por semilla, mediana de tres semillas. Cada llamada solicita 30 s, incluyendo preparación del inicio. Llegar al límite no significa haber resuelto a optimalidad. Los gaps de esta tabla usan la cota propia de cada llamada.','Small')
p('En el caso extremo 3.000/60, los gaps propios en ε = 0 son '+', '.join(f'{labels[m]}: {number(get("n3000_s60",m),"epsilon0_gap_percent"):.2f}%' for m in ('flow','lazy','fractional'))+'.')
p('La recomendación debe depender del tamaño, la dificultad y la necesidad de demostrar optimalidad. Este estudio mantiene flujo como referencia y evalúa por separado la separación en MIPSOL, los cortes en MIPNODE y la contribución de los inicios heurísticos.')

page();title('1. Datos, metas y diseño')
p('Se conservan los resultados y costes originales de Afforestation, BAU, FarmReturn y Firesmart. CARBON es un indicador binario del conjunto de datos y el coste una penalización de selección: se mantienen esas unidades. La referencia de representación fuera de asignaciones seleccionadas es cero.')
p('Los recortes son anidados y se obtienen por BFS sobre las aristas suministradas. La raíz está presente bajo BAU para CISJUNC y DENMINO. El catálogo de hasta 30 especies se mantiene anidado entre tamaños; el caso de 60 especies añade especies disponibles. Los IDs del modelo y del grafo se comprueban antes de resolver.')
p('El plan inicial común aplica BAU en la primera mitad del recorte BFS, que ya es conexa. La meta por especie es el mínimo entre 40% de su representación BAU en el recorte y 80% de su representación en ese plan. El presupuesto es 105% del coste inicial. Esta regla garantiza un inicio factible y evita confundir infeasibilidad con dificultad del solver.')
table([['Escenario','Unidades','Especies','Presupuesto','Metas limitadas por inicio'],
 *[[r['case'],r['n'],r['species'],f'{float(r["budget"]):.1f}',r['capped_targets']] for r in cases]], [115,75,75,110,130])
p('Tres umbrales de carbono: cero, techo de 90% del carbono del inicio, y carbono del inicio, recorridos en orden descendente. No se busca aquí el máximo global de carbono: se compara un mismo intervalo experimental, con un inicio común factible en todos los puntos.','Small')
p('Como el objetivo principal minimiza ese mismo coste, el presupuesto es un límite de factibilidad; no se presupone que quede saturado en los óptimos de cada ε.','Small')
p('Se usa la adaptación distribuida con multiscape::load_meseta(), no una reconstrucción de los datos finales del artículo de 2025. Las metas y el presupuesto son decisiones de este experimento; no reproducen el estudio completo de 11.109 unidades ni sus 155 features. Las tablas de unidades y metas permiten reconstruir cada escenario.','Small')

page();title('2. Métodos y controles')
table([['Variante','Conectividad e inicio'],['Flujo','Formulación exacta de una mercancía; inicio completo con flujos de un árbol.'],['MIPSOL','Lazy constraints que rechazan componentes desconectadas.'],['MIPSOL + MIPNODE','Mismas lazy constraints y separadores fraccionarios, 32 destinos, reutilizando la red.'],['Sin transferencia','Mismo inicio común; no reutiliza la solución del ε anterior.'],['Solo raíz','Cortes fraccionarios únicamente en el nodo raíz; MIPSOL permanece activo en todo el árbol.'],['Heurística adaptativa','Hasta 2 s de mejora local de un inicio factible, descontados de los 30 s. Controles equivalentes para flujo, lazy y MIPNODE.']],[135,370])
p('Diseño principal: diez casos, tres métodos, tres ε y tres semillas: 270 llamadas. Los casos de 1.500/30 y 3.000/60 se usan para la ablación sin transferencia (54 llamadas) y MIPNODE solo raíz (18). El piloto de 15 s selecciona hasta tres casos difíciles para los controles heurísticos; se añaden 81 llamadas en esa fase.')
p('Se añaden seis llamadas de sensibilidad a 120 s: ε = 0, semilla 1, las tres formulaciones y los casos 1.500/30 y 3.000/60. Los inicios son los mismos que en la comparación de 30 s, recuperados del punto anterior del recorrido.','Small')
p('El piloto selecciona casos si alguna variante no termina óptima o tarda más de 8 s. En los seleccionados, la heurística se activa en el primer ε y después si la llamada anterior no fue óptima, tardó más de 10 s o dejó gap mayor del 2%. Cada variante decide con su propio historial. No conoce las soluciones de los otros brazos.')
p('La mejora local prueba acciones más baratas y elimina unidades prescindibles. Comprueba todas las especies y el umbral de carbono; solo elimina una unidad si mantiene la conectividad. No llama a Gurobi ni usa DP. Las heurísticas internas de Gurobi siguen activas en todos los brazos.')
p('Gurobi nativo 14.0.0, multiscape 1.4.4, un hilo, semillas 1/2/3 y tolerancias 1e-9. Ejecución secuencial con orden rotatorio. Compilación y preparación de las formulaciones de conectividad antes del recorrido quedan fuera de los tiempos comparados. Se transfiere el plan entre ε, no el árbol de búsqueda. El límite temporal es nominal.','Small')
p('Las tres semillas repiten la búsqueda sobre el mismo escenario: no son tres paisajes independientes. Los rangos de las figuras describen variación entre búsquedas y no intervalos de confianza.','Small')

page();title('3. Escalabilidad: tiempo y calidad')
fig('scaling-time.png','Mediana del tiempo total del recorrido de tres ε; barras: rango de las tres semillas. Las mesetas próximas a 90 s reflejan llamadas que llegan al límite, no tiempos para resolver completamente. Los excesos temporales se conservan.')
fig('scaling-primal-dual.png','En ε = 0, mediana y rango de tres semillas. Arriba: exceso del coste frente al mejor plan observado. Abajo: distancia de la cota inferior a ese mismo coste. Se separa la calidad primal de la dual; la referencia observada no es un óptimo conocido de todos los casos.')
p('Un gap propio grande puede proceder de un plan caro aunque la cota inferior sea parecida a la de otro método. La comparación separa ambos efectos. Añadir especies puede reforzar la relajación y también dificultar la búsqueda; no se presupone una tendencia monótona.','Small')

page();title('4. Reutilización y cortes en el nodo raíz')
fig('ablations.png','Casos 1.500/30 y 3.000/60. Izquierda: tiempo total. Centro: exceso de coste en ε = 0 respecto al mejor plan observado. Derecha: gap propio. Sin transferencia conserva el mismo inicio factible común, pero no recibe el plan anterior.')
fig('root-cuts.png','Exceso de coste en ε = 0: flujo, lazy, cortes fraccionarios en todo el árbol y cortes solo en raíz. Las comparaciones conservan el presupuesto de 30 s por llamada.')

page();title('5. Qué aporta la heurística')
fig('heuristic.png','Tres casos elegidos por el piloto. Arriba: exceso de coste en ε = 0. Abajo: tiempo total. Cada formulación tiene su control con la misma política heurística; así no se atribuye a los callbacks una mejora causada por el inicio.')
table([['Coste mediano en ε = 0','Flujo: base → heur.','MIPSOL: base → heur.','MIPNODE: base → heur.'],
 *[[case,*[f'{median_cost(case,m):.1f} → {median_cost(case,a,"adaptive"):.1f}' for m,a in zip(('flow','lazy','fractional'),('adaptive_flow','adaptive_lazy','adaptive'))]] for case in ('n500_s30','n1500_s30','n3000_s60')]], [110,130,130,135])
p(f'La política activó la heurística en {metrics["heuristic_calls"]} llamadas y mejoró el coste de entrada en {metrics["heuristic_improvements"]}. Su tiempo está descontado del presupuesto. Un inicio mejor puede reducir el esfuerzo posterior, pero también puede consumir tiempo sin cambiar el plan final; los CSV conservan ambas mediciones.')
p('La política usa la dificultad del punto anterior. Si la dificultad cambia mucho entre ε, puede activar la heurística tarde o invertir tiempo en un punto fácil. La prueba evalúa esa política concreta, no una política óptima de asignación de tiempo.','Small')

page();title('6. Calidad de los recorridos multiobjetivo')
fig('frontiers.png','Puntos no dominados observados de la semilla 1: métodos básicos y variantes heurísticas. Trazos discontinuos: heurística adaptativa. Las líneas no representan soluciones intermedias factibles ni una frontera exacta completa.')
table([['Hipervolumen observado','Flujo','MIPSOL','MIPNODE'],*[[case,*[f'{hv(case,m):.1f}%' for m in ('flow','lazy','fractional')]] for case in ('n100_s30','n500_s30','n1500_s30','n3000_s60')]], [190,105,105,105])
p('Además del coste por umbral se calcula el hipervolumen de los tres puntos devueltos y del inicio común. Se usa el mismo punto de referencia por escenario: coste 101% del inicio y carbono cero. La referencia reúne todos los planes validados, incluidas las ablaciones, los 120 s, las repeticiones temporales y las exploraciones posteriores. Estos planes no se transfieren retrospectivamente a otros métodos.')
p('Un 100% significa igualar esa referencia observada, no haber obtenido la frontera verdadera. Tampoco una buena solución en un ε garantiza que esté refinada lexicográficamente dentro de sus empates de coste. Se mantienen los valores reales de carbono de cada plan.','Small')

page();title('7. Mapas y factibilidad independiente')
fig('maps.png','Planes en ε = 0, semilla 1: 500/30 arriba y 1.500/30 abajo. Azul: Afforestation; verde: BAU; amarillo: FarmReturn; violeta: Firesmart; gris: no seleccionado. Contorno rojo: raíz. Cada pie indica coste, carbono y gap propio.')
p(f'Los {metrics["independently_validated"]} planes finales se comprueban de nuevo con las aristas y tablas originales, usando IDs externos: una componente, raíz incluida, acciones permitidas, metas, presupuesto y carbono. Residuo máximo en las filas del modelo: {metrics["max_residual"]:.2g}. Menor razón de cumplimiento de metas: {metrics["minimum_target_ratio"]:.3f}.')
p(f'Se conservaron {metrics["fallbacks"]} planes iniciales como respaldo en lugar del plan del solver. Desbordamientos de más de un segundo sobre el límite nominal: {metrics["overshoots"]}. Mayor duración con presupuesto de 30 s: {metrics["maximum_wall_at_30_seconds"]:.2f} s; mayor duración del conjunto, incluyendo las llamadas de 120 s: {metrics["maximum_wall_seconds"]:.2f} s.','Small')

page();title('8. Sensibilidad a 120 segundos')
p('Esta comparación conserva caso, semilla, ε e inicio. Solo amplía el presupuesto de 30 a 120 s. Se muestra la pareja de la semilla 1; los resultados de 30 s no son medianas en esta tabla.')
longrows=[['Caso / método','Coste 30 s','Coste 120 s','Gap 30 s','Gap 120 s']]
for case in ('n1500_s30','n3000_s60'):
 for m in ('flow','lazy','fractional'):
  short=next(r for r in data if r['case']==case and r['method']==m and r['phase']=='main' and r['seed']=='1' and float(r['epsilon'])==0)
  long=next(r for r in data if r['case']==case and r['method']==m and r['phase']=='long_budget')
  longrows.append([case+' / '+labels[m],f'{float(short["cost"]):.1f}',f'{float(long["cost"]):.1f}',f'{100*float(short["gap"]):.2f}%',f'{100*float(long["gap"]):.2f}%'])
table(longrows,[185,80,80,80,80])
p('El tiempo adicional puede mejorar el plan, la cota o ambos. Una sola semilla no describe toda la variabilidad; esta fase sirve para comprobar que la conclusión de 30 s no se presenta como si fuera independiente del presupuesto.')
p('Los costes y cotas de esta fase también forman parte de la referencia observada usada para auditar cotas y calcular exceso de coste. No se transfieren sus planes a las llamadas anteriores ni a los otros métodos.','Small')
p(f'Incidencias temporales: se conservan {metrics["overshoots"]} desbordamientos de más de un segundo del conjunto principal. Se hicieron {metrics["timing_recheck_runs"]} llamadas diagnósticas adicionales, repitiendo hasta dos familias completas caso/fase/semilla, sin reemplazar los resultados originales. En esas repeticiones hubo {metrics["timing_recheck_overshoots"]} desbordamientos. La causa no se presume; los CSV incluyen CPU y tiempo real de la repetición.','Small')
p('La referencia observada también incorpora planes y cotas válidos de esas repeticiones. Sus tiempos no se mezclan en las medianas principales. Los excesos del límite impiden interpretar el presupuesto nominal como igualdad estricta de tiempo real.','Small')

page();title('9. Exploración: qué destinos separar')
p('La política original ordena los destinos por su valor fraccionario y conserva el orden de índices en los empates. Con límite de 32 destinos, aumentar el tamaño del grafo no aumenta la cobertura geográfica de esos destinos. Esto motivó una prueba exploratoria durante el experimento, no una hipótesis fijada antes de observar los casos grandes.')
p('La alternativa elige 32 destinos mediante muestreo de puntos alejados en el grafo: maximiza el valor fraccionario multiplicado por la distancia al destino ya elegido más cercano, incluyendo la raíz. Cambia solo el orden y selección de destinos; las desigualdades siguen siendo las mismas y MIPSOL mantiene la comprobación obligatoria de todos los candidatos.')
p('El diseño cruza ambas políticas con una caché de cortes fraccionarios idénticos: mismo destino y mismo separador. Nunca evita la comprobación MIPSOL. Puede ahorrar reenvíos, pero también reducir la fortaleza de la relajación si Gurobi descarta un corte y la caché impide volver a proponerlo; se mide sin presuponer una mejora.')
fig('diverse-targets.png','Control 2 × 2: orden original/repartido y con/sin caché. Misma semilla, ε = 0, inicio, presupuesto de 30 s y backend. Mediana de tres semillas; 36 llamadas en total. No es un recorrido multiobjetivo completo con las nuevas políticas.')
policy_order=('fractional_original','fractional_original_dedup','fractional_diverse','fractional_diverse_dedup')
table([['Coste mediano','Original','Original + caché','Repartido','Repartido + caché'],
 *[[case,*[f'{float(next(r for r in diverse if r["case"]==case and r["method"]==m)["median_cost"]):.1f}' for m in policy_order]] for case in ('n500_s30','n1500_s30','n3000_s60')]], [135,92,93,92,93])
p('La unidad experimental no modifica bridge.cpp ni las llamadas anteriores. Se comprueba la selección sobre un camino y se contrastan las cuatro políticas con siete umbrales enumerados: 28 llamadas de corrección. Los contadores son cortes enviados, no necesariamente únicos retenidos por Gurobi.','Small')
p('Repartir destinos no mejora el coste mediano de 500/30 ni 1.500/30; en 3.000/60 apenas lo cambia. La caché original mejora el control de 1.500/30, pero empeora los otros dos. Evitar reenvíos no evita recalcular el mincut en esta implementación: la caché se consulta después. No hay una política nueva que domine los tres casos.','Small')

page();title('10. Exploración: reforzar la selección')
p('Con variables binarias, los enlaces x_ia ≤ w_i, w_i ≤ suma_a x_ia y la cardinalidad suma_a x_ia ≤ 1 implican w_i = suma_a x_ia. Al relajar integridad, los enlaces individuales pueden ser más débiles que esa igualdad. Por tanto se prueba añadirla sin cambiar el conjunto de planes enteros.')
p('El script verifica las filas de cardinalidad antes de aplicar esta transformación: no sería válida en general para acciones concurrentes. Se mantienen los inicios, ε = 0, semilla 1 y presupuesto 30 s de las llamadas principales. Es un control exploratorio de una sola semilla, no una comparación escalable replicada.')
identity_rows=[['Caso / método','Coste base','Coste con identidad','Gap base','Gap con identidad']]
for r in reinforced:
 base=next(a for a in data if a['case']==r['case'] and a['method']==r['method'] and a['phase']=='main' and a['seed']=='1' and float(a['epsilon'])==0)
 identity_rows.append([r['case']+' / '+labels[r['method']],f'{float(base["cost"]):.1f}',f'{float(r["cost"]):.1f}',f'{100*max(0,float(base["gap"])):.2f}%',f'{100*max(0,float(r["gap"])):.2f}%'])
table(identity_rows,[185,80,80,80,80])
table([['LP sin conectividad','Enlaces originales','Con identidad'],
 *[[case,*[f'{float(next(r for r in selection_lp if r["case"]==case and r["formulation"]==m)["LP_objective"]):.2f}' for m in ('original','identity')]] for case in ('n500_s30','n1500_s30','n3000_s60')]], [225,140,140])
p('La segunda tabla relaja todas las variables desde la entrada y excluye conectividad. No es la cota raíz que Gurobi obtiene tras presolve y cortes del MILP. Un refuerzo lineal válido puede cambiar el recorrido de búsqueda sin mejorar todos los tiempos o planes; se muestran ambos resultados.','Small')
p('La identidad eleva la cota de los tres LP, pero su efecto en el MILP es mixto: mejora algunas llamadas y empeora otras. No justifica sustituir la configuración actual con una sola semilla.','Small')

page();title('11. Cómo interpretar y aplicar el resultado')
p('<b>Conservar flujo como referencia:</b> la ventaja anterior de callbacks en casos pequeños no se mantiene de forma universal. En 500/30 y 1.500/30, flujo entrega mejores costes medianos que los dos callbacks básicos a 30 s. En 3.000/60, ampliar flujo a 120 s alcanza coste 2.678,5 y gap propio del 1,25% en la semilla 1: el límite de 30 s ocultaba una mejora importante. Es una sensibilidad de una semilla, no una comparación replicada a 120 s.')
p('<b>Separar MIPSOL y MIPNODE:</b> la separación fraccionaria añade trabajo. Debe justificar ese coste con mejores planes, mejores cotas o menos tiempo. La variante solo raíz sirve como control de ese equilibrio; no sustituye la comprobación de conectividad de todos los candidatos enteros.')
p('<b>Usar inicios con controles equivalentes:</b> en 3.000/60 la heurística mejora los tres métodos, con costes medianos finales de 3.532,3, 3.708,4 y 3.756,3 para flujo, MIPSOL y MIPNODE. En 1.500/30 no mejora todas las variantes. Durante los recorridos principales cada método reutiliza únicamente su propio plan anterior; los controles sin transferencia conservan el inicio común.')
p('<b>Cotas y referencia observada:</b> se audita que ninguna cota válida supere un plan factible conocido. El mejor coste observado no se llama óptimo si no hay una cota que lo certifique. Se distingue el certificado propio del solver del certificado obtenido al combinar cotas de las variantes exactas.')
p('Este es un estudio con recortes, especies seleccionadas, cuatro acciones excluyentes y un rango de carbono conocido factible. No incluye acciones concurrentes, buffers ni decisiones temporales. No demuestra el rendimiento del caso completo ni implementa todavía un selector automático de formulación en producción.')
p('Se conservan protocolo, piloto, 429 resultados, validación independiente, resumen, calidad de frontera muestreada, mapas y scripts reproducibles. Todos los cambios siguen aislados en la rama experimental; no se ha sustituido el solver público de multiscape.','Small')

def footer(canvas,doc):
 canvas.setFont('Text',8);canvas.setFillColor(colors.HexColor('#52615c'))
 canvas.line(44,40,551,40);canvas.drawString(44,27,'Multiscape | Meseta a mayor escala | 02-12-2026');canvas.drawRightString(551,27,str(doc.page))
dest=root/'output/pdf/multiscape-meseta-escalabilidad-callbacks.pdf'
SimpleDocTemplate(str(dest),pagesize=(595.28,841.89),leftMargin=44,rightMargin=44,topMargin=43,bottomMargin=54).build(story,onFirstPage=footer,onLaterPages=footer)
css='body{max-width:1080px;margin:40px auto;font:17px/1.6 Arial;color:#243b35;padding:0 24px}img{width:100%;height:auto}table{border-collapse:collapse;width:100%;font-size:15px}td{padding:10px;border-bottom:1px solid #dce5e0}tr:first-child{background:#e5efeb;font-weight:bold}hr{margin:45px 0;border:0;border-top:1px solid #d9e3df}'
(out/'informe.html').write_text('<!doctype html><html lang="es"><meta charset="utf-8"><title>Meseta a mayor escala</title><style>'+css+'</style><body>'+''.join(web)+'</body></html>',encoding='utf-8')
print(dest)
