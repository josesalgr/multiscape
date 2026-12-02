"""Report from completed development and untouched spatial validation."""
from pathlib import Path
import csv,json,html,statistics,os
from reportlab.platypus import SimpleDocTemplate,Paragraph,Spacer,Image,Table,TableStyle,PageBreak
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet,ParagraphStyle
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from PIL import Image as PILImage
root=Path(__file__).resolve().parents[3]
def configured_path(name,default):
 p=Path(os.environ.get(name) or default)
 return p if p.is_absolute() else root/p
default_results=root/'experiments/gurobi-rcpp/connectivity-validation-results'
out=configured_path('MULTISCAPE_CONNECTIVITY_RESULTS',default_results)
report_pdf=configured_path('MULTISCAPE_CONNECTIVITY_PDF',root/'output/pdf/multiscape-motor-conectividad-validacion.pdf' if out==default_results else out/'informe.pdf')
def read(name):
 with (out/name).open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
d=read('validated-runs.csv');summary=read('summary.csv');cases=read('cases.csv')
frozen=read('frozen-selection.csv');tasks=read('heldout-selection-assessment.csv')
metrics=json.loads((out/'metrics.json').read_text());scores=read('development-selection-scores.csv')
names={'flow':'Flujo','lazy':'MIPSOL','root':'MIPSOL + MIPNODE en raíz'}
def label(policy):
 return names[policy.split('_')[0]]+(' + heurística' if '_heur' in policy else '')
def num(x,digits=1):return f'{float(x):.{digits}f}'
for name,file in [('Text','arial.ttf'),('Bold','arialbd.ttf')]:pdfmetrics.registerFont(TTFont(name,str(Path('C:/Windows/Fonts')/file)))
pdfmetrics.registerFontFamily('Text',normal='Text',bold='Bold')
styles=getSampleStyleSheet()
styles.add(ParagraphStyle(name='Cover',fontName='Bold',fontSize=25,leading=31,textColor=colors.HexColor('#163d42'),spaceAfter=15))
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

p('Un motor común de conectividad<br/>Desarrollo y validación espacial','Cover')
p('Flujo, MIPSOL y MIPNODE solo en raíz. Meseta, cuatro regiones, 500 y 1.500 unidades. 2 de diciembre de 2026.','Small')
p('Se implementan los cuatro pasos acordados: una interfaz común exacta, control de inicios y transferencia entre ε, combinación de heurística con cortes fraccionarios solo en raíz, y evaluación en regiones nuevas con distintos presupuestos de tiempo.')
p(f'<b>{metrics["runs"]} llamadas comparadas y verificadas</b>: 144 de desarrollo, 24 de control sin transferencia y 144 de validación. Se añaden 84 llamadas contra un oráculo enumerado. El solver declara OPTIMAL en {metrics["native_optimal"]} llamadas comparadas; {metrics["externally_certified"]} planes quedan certificados al combinar cotas válidas del mismo escenario.')
table([['Paso','Implementación y evidencia'],['Motor común','connectivity_prepare(), connectivity_solve() y connectivity_sweep(); tres políticas de conectividad sobre la misma base.'],['Inicios','Inicio factible común, mejora local de hasta 2 s y transferencia del plan propio. Desarrollo factorial y ablación sin transferencia.'],['Combinación nueva','MIPSOL en todo el árbol y separación fraccionaria solo en raíz, con y sin heurística.'],['Validación','Dos regiones reservadas sin solapamiento con desarrollo ni con las 3.000 unidades del ensayo anterior; límites de 15 y 60 s.']],[115,390])
p(f'<b>Elección congelada en desarrollo:</b> {label(metrics["selected_policy"])}. En validación iguala el mejor coste de las tres políticas congeladas en {metrics["heldout_best_or_tied"]} de {metrics["heldout_tasks"]} tareas emparejadas. Arrepentimiento mediano: {num(metrics["heldout_median_regret"],2)}%; máximo: {num(metrics["heldout_max_regret"],2)}%.')
p('Arrepentimiento: exceso de coste respecto a la mejor de las tres alternativas en el mismo caso, ε, presupuesto y semilla. No es distancia al óptimo global. La política no se reajusta tras observar la validación.','Small')

page();title('1. Motor común y garantías')
p('El motor recibe un modelo de coste compilado en R, el grafo, las columnas de selección y acciones, y un inicio factible. Una preparación común conserva la matriz base y añade flujo si se elige esa vía. La alternativa MIPSOL usa lazy constraints; la variante raíz conserva MIPSOL y limita los cortes fraccionarios MIPNODE al nodo raíz.')
p('Se conserva el separador original: hasta 32 destinos ordenados por valor fraccionario, con red mincut reutilizable. No se adoptan las variantes de reparto espacial ni caché de cortes del ensayo anterior.','Small')
p('Cada llamada añade el umbral ε, elige entre el inicio común y el plan propio anterior cuando es factible y más barato, mejora opcionalmente ese inicio y llama al puente Rcpp que utiliza la API C de Gurobi. El modelo nativo se crea en cada llamada: reutilizar el plan no reutiliza el árbol de búsqueda.')
p('La interfaz experimental está separada del solver público del paquete. Su contrato en esta prueba es: raíz fija, acciones excluyentes, todas las acciones disponibles por unidad, costes no negativos y un inicio conocido factible para cada umbral. No implementa acciones concurrentes, conectividad por acción, buffers ni decisiones temporales.')
table([['Comprobación','Resultado'],['Oráculo de seis unidades','84 soluciones coinciden con enumeración: tres backends × heurística sí/no × transferencia sí/no × siete umbrales.'],['Inicio inválido','Rechazado antes de optimizar.'],['Modelo base','Se conserva tras preparar y resolver las variantes, comprobado por serialización.'],['Planes grandes','Componentes, raíz, acciones, metas, carbono, presupuesto y coste recalculados desde los datos originales.'],['Cotas','Ninguna cota válida supera un plan factible conocido del mismo escenario y umbral.']],[145,360])
p('Si la preparación consume el presupuesto, se devuelve el inicio factible con estado PREPARATION_LIMIT y cota trivial cero para este contrato de costes no negativos; no se declara optimalidad. Los planes del solver también se validan y existe respaldo por el inicio factible.','Small')
p('API: source("experiments/gurobi-rcpp/connectivity-engine/setup.R"); engine &lt;- connectivity_prepare(z, "root"); results &lt;- connectivity_sweep(engine, epsilon, seconds = 30, heuristic = TRUE, reuse = TRUE).','Small')

page();title('2. Regiones, datos y separación espacial')
fig('regions.png','Azules: desarrollo; naranjas: validación. Cada región muestra su recorte de 1.500 unidades; el de 500 es un subconjunto BFS conectado. Los cuatro recortes mayores son disjuntos. Los círculos marcan las raíces.')
table([['Caso','Conjunto','Raíz','Coste inicio','CARBON inicio','Metas limitadas'],
 *[[r['case'],'Desarrollo' if r['split']=='development' else 'Validación',r['root'],num(r['seed_cost']),r['seed_carbon'],r['capped_targets']] for r in cases]], [100,90,65,90,85,75])
p('Se usa la adaptación distribuida con multiscape::load_meseta(), con Afforestation, BAU, FarmReturn y Firesmart. CARBON es un crédito binario y el coste una penalización original; no son toneladas ni euros. La referencia de distribución es cero y los resultados se acreditan desde los efectos. No se reconstruyen los datos finales del artículo de 2025.','Small')
p('Cada región usa 30 especies presentes bajo BAU en el inicio de su recorte de 500 unidades; el catálogo se conserva al ampliar a 1.500. Puede diferir entre regiones. La meta es min(40% BAU en el recorte, 80% BAU en el inicio). Presupuesto: 105% del coste inicial. Son decisiones experimentales y no metas del artículo completo.','Small')

page();title('3. Desarrollo: heurística y transferencia')
fig('development.png','Cuatro escenarios de desarrollo, 30 s por llamada. Coste mediano en ε = 0, expresado como exceso sobre el mejor plan observado. Dos semillas. Comparación factorial con y sin la misma heurística para cada backend.')
fig('transfer.png','Control en las dos regiones de desarrollo a 1.500 unidades: flujo y raíz, ambos con heurística. Sin transferencia conserva el mismo inicio común, pero no usa el plan del ε anterior. La heurística sigue activa.')
p('La mejora local prueba acciones más baratas y elimina unidades prescindibles mientras preserva todas las metas, el carbono y la conectividad. No usa DP ni llama a otro solver. Dispone de hasta 2 s por llamada, descontados del presupuesto; Gurobi conserva sus heurísticas internas.','Small')

page();title('4. Políticas congeladas y validación')
table([['Backend','Política elegida','Rango medio en desarrollo'],
 *[[names[r['backend']],label(r['policy']),num(r['rank'],3)] for r in frozen]], [110,285,110])
p('En desarrollo se asigna un rango de coste a las seis políticas dentro de cada caso, semilla y ε. Se promedia con igual peso, se elige heurística sí/no por backend y después un backend global. Empates: preferir sin heurística y orden flujo/MIPSOL/raíz. Se escribe la elección después de 168 llamadas y antes de resolver cualquier caso reservado.')
fig('heldout-quality.png','Regiones reservadas: costes medianos en ε = 0, con presupuestos nominales de 15 s arriba y 60 s abajo. Cada backend usa la política de inicio elegida exclusivamente en desarrollo. La referencia observada reúne los planes validados del mismo caso; no es un oráculo.')
p('La selección prioriza coste con presupuesto fijo. No optimiza explícitamente tiempo de certificación ni coste de preparación. Las dos semillas repiten la búsqueda sobre el mismo paisaje y no son réplicas ecológicas independientes.','Small')

page();title('5. Calidad primal, cota y generalización')
fig('heldout-primal-dual.png','Arriba: exceso del coste sobre el mejor plan observado. Abajo: distancia de la cota inferior a ese mismo coste. Líneas: medianas; barras: rango de dos semillas. Se muestran los valores reales de 15 y 60 s, sin atribuir un gap grande automáticamente a una cota débil.')
p('Cada presupuesto corresponde a un recorrido nuevo con su propio historial de inicios. Los puntos de 15 y 60 s no son instantáneas de la misma optimización; un mayor límite no garantiza mejorar todas las llamadas de otra trayectoria.','Small')
assessment=[['Caso / presupuesto','Mejor o empate','Arrepentimiento mediano','Máximo']]
for case in [r['case'] for r in cases if r['split']=='validation']:
 for budget in (15,60):
  a=[r for r in tasks if r['case']==case and float(r['budget'])==budget]
  assessment.append([case+f' / {budget}s',f'{sum(r["tied_best"]=="TRUE" for r in a)}/{len(a)}',num(statistics.median(float(r['regret_percent']) for r in a),2)+'%',num(max(float(r['regret_percent']) for r in a),2)+'%'])
table(assessment,[150,90,140,125])
p('La tabla evalúa la única política global congelada frente a los tres backends congelados en tareas emparejadas. Las tareas comparten dos regiones y no deben interpretarse como 48 paisajes independientes. Un resultado favorable no establece superioridad universal.','Small')

page();title('6. Mapas y validación independiente')
fig('maps.png','Validación: regiones 3 y 4 a 1.500 unidades, semilla 1, ε = 0 y 60 s. Flujo y raíz sin mejora local; MIPSOL con ella, según la elección congelada. Azul: Afforestation; verde: BAU; amarillo: FarmReturn; violeta: Firesmart; gris: no seleccionado. Contorno rojo: raíz. Cada panel muestra coste, carbono y gap propio.')
p(f'Los {metrics["independently_validated"]} planes se validan desde el grafo y las tablas originales usando IDs externos. También se vuelven a calcular las metas y el presupuesto desde BAU y se comprueba la matriz compilada. Se publica decisions.csv con unidad y acción de cada plan para conservar los resultados fuera de los RDS locales.')
p('Los costes no deben compararse directamente entre regiones con distintos catálogos y disponibilidad de especies. Las comparaciones de métodos se realizan dentro del mismo escenario.','Small')

page();title('7. Tiempo, preparación y reproducibilidad')
timings=[['Caso / límite','Flujo','MIPSOL','Raíz']]
for case in [r['case'] for r in cases if r['split']=='validation']:
 for budget in (15,60):
  cells=[]
  for b in ('flow','lazy','root'):
   a=next(r for r in summary if r['phase']=='validation' and r['case']==case and int(r['budget'])==budget and r['backend']==b)
   cells.append(num(a['median_sweep_seconds'],2)+' → '+num(a['median_sweep_with_setup'],2)+f' s ({a["solver_optimal"]}/{a["runs"]})')
  timings.append([case+f' / {budget}s',*cells])
table(timings,[115,130,130,130])
p('Cada celda: mediana del tiempo de las tres llamadas ε → mediana añadiendo una preparación de la formulación por recorrido. Se calcula la mediana de las dos semillas de cada escenario, sin mezclar regiones. Entre paréntesis: llamadas OPTIMAL del propio solver entre seis. La compilación común verificada de los modelos de coste y carbono se publica en cases.csv y queda separada de ambas columnas.')
p('La inicialización de R y la carga/compilación del puente Rcpp al iniciar el proceso quedan fuera de estos tiempos. Todos los métodos comparten ese puente. No se mide el tiempo total de arrancar una sesión vacía.','Small')
p('La validación posterior al solve y el guardado de checkpoints quedan fuera del tiempo por llamada. El tiempo de recorrido de la tabla es la suma de esas llamadas, no todo el tiempo real del ejecutor.','Small')
p(f'Gurobi nativo 14.0.0, un hilo, semillas 1/2 y tolerancias 1e-9. Orden rotatorio de políticas. Hubo {metrics["overshoots"]} excesos de más de un segundo; mayor duración observada: {num(metrics["max_wall"],2)} s. Se conservan todos. TimeLimit es nominal, no un plazo externo estricto.')
p('El protocolo, los modelos iniciales, las políticas, las decisiones y cada llamada se guardan por separado. El ejecutor reanuda desde CSV/RDS y restaura el plan previo de cada política. El análisis comprueba de nuevo que la elección congelada se obtiene usando solo desarrollo. Los scripts de QA renderizan todas las páginas y los hashes de texto normalizan CRLF a LF.','Small')

page();title('8. Qué queda demostrado y cómo seguir')
p(f'<b>Motor común operativo:</b> las tres políticas comparten preparación, gestión de inicios, presupuesto y validación. Han pasado 84 comparaciones exactas pequeñas y {metrics["runs"]} llamadas sobre datos adaptados de Meseta. No se ha sustituido el solver público de multiscape.')
p(f'<b>Selección fuera de muestra:</b> se eligió {label(metrics["selected_policy"])} sin observar validación. Obtiene mejor coste o empate en {metrics["heldout_best_or_tied"]}/{metrics["heldout_tasks"]} tareas; su peor exceso frente al mejor backend emparejado es {num(metrics["heldout_max_regret"],2)}%. Estos números determinan cuánto confiar en una elección única para estos escenarios.')
p(f'<b>Combinación raíz + heurística:</b> en las {metrics["root_heuristic_pairs"]} tareas de desarrollo emparejadas con raíz sin heurística, obtiene menor coste en {metrics["root_heuristic_better"]}, empata en {metrics["root_heuristic_tied"]} y empeora en {metrics["root_heuristic_worse"]}. Se compara la política durante todo el recorrido, incluidos sus propios planes previos. No utiliza DP ni evalúa todas las heurísticas posibles.')
p(f'<b>Transferencia entre ε:</b> después del primer umbral hay {metrics["transfer_pairs_after_first"]} pares comparables con heurística activa en ambos brazos. Reutilizar el plan propio mejora {metrics["transfer_better"]}, empata {metrics["transfer_tied"]} y empeora {metrics["transfer_worse"]}. El primer ε se publica pero se excluye de este recuento porque todavía no existe un plan anterior.')
p('<b>Tiempo y prueba de optimalidad:</b> un plan mejor, una cota mejor y una certificación más rápida son resultados diferentes. Conviene conservar ambas familias exactas y hacer explícito qué criterio se prioriza antes de fijar una configuración de producción.')
p('<b>Recomendación para estos escenarios:</b> usar flujo con transferencia como referencia operativa, con las opciones de inicio fijadas en desarrollo. Mantener los callbacks disponibles para comparar casos nuevos. La mejora local previa y la separación en raíz no justifican una activación universal.','Small')
p('<b>Prioritizr:</b> esta fase no vuelve a medirlo. La ventaja anterior y los problemas de contigüidad detectados se referían a la versión y configuración auditadas entonces. No se extrapolan aquí a todos los usos del paquete ni a estas regiones nuevas.')
p('Limitaciones: dos regiones de desarrollo y dos reservadas, dos semillas por escenario, 30 especies locales, cuatro acciones excluyentes, raíz fija y tres umbrales en un rango conocido factible. No es una frontera Pareto completa ni una evaluación del caso regional completo. La integración pública y un selector dependiente de características de cada caso quedan fuera de esta implementación experimental.','Small')

def footer(canvas,doc):
 canvas.setFont('Text',8);canvas.setFillColor(colors.HexColor('#52615c'))
 canvas.line(44,40,551,40);canvas.drawString(44,27,'Multiscape | Motor común y validación espacial | 02-12-2026');canvas.drawRightString(551,27,str(doc.page))
dest=report_pdf;dest.parent.mkdir(parents=True,exist_ok=True)
SimpleDocTemplate(str(dest),pagesize=(595.28,841.89),leftMargin=44,rightMargin=44,topMargin=43,bottomMargin=54,title='Multiscape: motor común y validación espacial',author='Multiscape experiments').build(story,onFirstPage=footer,onLaterPages=footer)
css='body{max-width:1080px;margin:40px auto;font:17px/1.6 Arial;color:#243b35;padding:0 24px}img{width:100%;height:auto}table{border-collapse:collapse;width:100%;font-size:15px}td{padding:9px;border-bottom:1px solid #dce5e0}tr:first-child{background:#e5efeb;font-weight:bold}hr{margin:45px 0;border:0;border-top:1px solid #d9e3df}'
(out/'informe.html').write_text('<!doctype html><html lang="es"><meta charset="utf-8"><title>Motor común y validación espacial</title><style>'+css+'</style><body>'+''.join(web)+'</body></html>',encoding='utf-8')
print(dest)
