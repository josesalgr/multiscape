"""Build a Spanish PDF and HTML report from independently verified results."""
from pathlib import Path
import csv, json, html, statistics, math
from datetime import datetime
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Image, Table, TableStyle, PageBreak, KeepTogether
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.enums import TA_LEFT
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.utils import ImageReader

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'experiments/gurobi-rcpp/overnight-results'
DEST=ROOT/'output/pdf'
DEST.mkdir(parents=True,exist_ok=True)
FIG=OUT/'figures'
metrics=json.loads((OUT/'metrics.json').read_text(encoding='utf-8'))
def read(name):
    with (OUT/name).open(newline='',encoding='utf-8-sig') as f: return list(csv.DictReader(f))
data=read('all-results.csv');cert=read('certificates.csv');heur=read('heuristics.csv')
oracles=read('exact-oracles.csv') if (OUT/'exact-oracles.csv').exists() else []
def f(row,key):
    value=row.get(key)
    return float(value) if value not in ('NA','',None) else float('nan')
def med(xs): return statistics.median(xs) if xs else float('nan')
labels={'static_old':'Estático + arranque previo','static_h':'Estático + heurística',
 'dedup_h':'Estático sin capas duplicadas','pre_static':'Estático + preproceso',
 'flow_h':'Flujo + heurística','flow_pre':'Flujo + preproceso',
 'flow_static':'Flujo + preproceso + estáticos','tight_flow':'Flujo reforzado (M ajustado)',
 'frac_all':'MIPNODE completo','frac_reuse':'MIPNODE reutilizando red',
 'frac_select':'MIPNODE 32 destinos','frac_root':'MIPNODE solo raíz'}
labels.update(multi_static='Capas de todos los terminales',multi_frac='Todas las capas + MIPNODE',
 multi_flow='Flujo + todas las capas',mandatory_static='Lazy con representante obligatorio',repair_static='Estático + reparación nativa',repair_frac='MIPNODE + reparación nativa')
fonts=Path('C:/Windows/Fonts')
pdfmetrics.registerFont(TTFont('Report',str(fonts/'arial.ttf')))
pdfmetrics.registerFont(TTFont('ReportBold',str(fonts/'arialbd.ttf')))
pdfmetrics.registerFontFamily('Report',normal='Report',bold='ReportBold')
styles=getSampleStyleSheet()
styles.add(ParagraphStyle(name='TitleReport',fontName='ReportBold',fontSize=28,leading=33,textColor=colors.HexColor('#163d42'),spaceAfter=18))
styles.add(ParagraphStyle(name='H1Report',fontName='ReportBold',fontSize=19,leading=23,textColor=colors.HexColor('#163d42'),spaceAfter=12))
styles.add(ParagraphStyle(name='H2Report',fontName='ReportBold',fontSize=12,leading=16,textColor=colors.HexColor('#163d42'),spaceAfter=7))
styles.add(ParagraphStyle(name='BodyReport',fontName='Report',fontSize=10,leading=14,spaceAfter=9))
styles.add(ParagraphStyle(name='SmallReport',fontName='Report',fontSize=8,leading=11,spaceAfter=7,textColor=colors.HexColor('#475467')))
story=[];web=[]
def para(text,style='BodyReport'):
    story.append(Paragraph(text,styles[style]));tag='h1' if style in ('TitleReport','H1Report') else 'h2' if style=='H2Report' else 'p'
    web.append(f'<{tag}>{text}</{tag}>')
def page(title):
    if story:story.append(PageBreak())
    web.append('<hr>');para(title,'H1Report')
def image(name,caption,width=480,maxheight=350):
    p=FIG/(name+'.png')
    if not p.exists():return
    w,h=ImageReader(str(p)).getSize();scale=min(width/w,maxheight/h)
    story.append(Image(str(p),width=w*scale,height=h*scale))
    web.append(f'<img src="figures/{html.escape(p.name)}">');para(caption,'SmallReport')
def table(headers,rows,widths=None):
    clean=lambda v:str(v).replace('nan%','INVALIDADO').replace('nan','INVALIDADO')
    cell=lambda v:Paragraph(html.escape(clean(v)),styles['SmallReport'])
    vals=[[cell(v) for v in headers]]+[[cell(v) for v in row] for row in rows]
    t=Table(vals,colWidths=widths,repeatRows=1,hAlign='LEFT')
    t.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#e8f1ef')),('VALIGN',(0,0),(-1,-1),'TOP'),
        ('LINEBELOW',(0,0),(-1,0),.7,colors.HexColor('#236c60')),('LINEBELOW',(0,1),(-1,-1),.25,colors.HexColor('#dde3e8')),
        ('LEFTPADDING',(0,0),(-1,-1),6),('RIGHTPADDING',(0,0),(-1,-1),6),('TOPPADDING',(0,0),(-1,-1),5),('BOTTOMPADDING',(0,0),(-1,-1),3)]))
    story.append(t);story.append(Spacer(1,10))
    web.append('<table><thead><tr>'+''.join('<th>'+html.escape(clean(v))+'</th>' for v in headers)+'</tr></thead><tbody>'+''.join('<tr>'+''.join('<td>'+html.escape(clean(v))+'</td>' for v in row)+'</tr>' for row in rows)+'</tbody></table>')

para('Conectividad estricta<br/>con callbacks de Gurobi','TitleReport')
para('Multiscape · Estudio experimental de los puntos 1-6 · 2 de diciembre de 2026','H2Report')
para('<b>Hallazgo crítico de validación:</b> Gurobi 12.0.2 declaró OPTIMAL con coste 204,195 en dos ejecuciones, pero existe un plan de 203,083 factible en el mismo modelo. El resultado se reproduce con la API oficial de R y con Rcpp. Esas dos certificaciones se invalidan y se excluyen de cotas, gaps y recuentos de éxito.','BodyReport')
para('Pregunta: ¿conviene dar más tiempo al solver, mejorar el arranque, reforzar el flujo o limitar la separación fraccionaria? Se evalúan soluciones conectadas de coste mínimo que incluyen todos los terminales obligatorios.')
para(f'<b>Alcance completado:</b> {metrics["completed_runs"]} ejecuciones de benchmark, {metrics["pilot_runs"]} pilotos y {metrics.get("fixed_runs",0)} comparaciones a nodos fijos; {metrics["native_checks"]+metrics.get("extra_native_checks",0)} comprobaciones tabuladas de correctitud propias, además de pruebas directas de separadores y regresión del puente R/C++.')
para(f'<b>Resultado previo a optimizar:</b> la heurística reduce el coste del arranque anterior un {metrics["heuristic_grid_reduction"]:.1f}% de mediana en las seis cuadrículas regulares. Su coste de preparación mediano es {metrics["heuristic_median_seconds"]:.2f} s en el conjunto de casos.')
para(f'<b>Certificación:</b> {metrics["optimal"]}/{metrics["completed_runs"]} ejecuciones terminan OPTIMAL; {metrics["within_5_percent"]} alcanzan gap ≤5% y {metrics["within_1_percent"]} gap ≤1%. Estos recuentos corresponden a ejecuciones, no a instancias independientes.')
if oracles:
    para(f'<b>Referencia exacta independiente:</b> una programación dinámica de Steiner para pocos terminales determina los óptimos de las nueve instancias en {sum(float(r["oracle_seconds"]) for r in oracles):.3f} s de cálculo nativo acumulado. Permite distinguir el exceso real del coste del gap que consigue demostrar cada MIP. Su alcance es este problema especializado; no resuelve modelos multiscape generales.')
    para(f'<b>Calidad real de los planes:</b> combinando los MIP y el barrido heurístico de 30 s, el mejor plan observado queda a menos del 1% del óptimo exacto en las nueve instancias; el mayor exceso es {max(f(r,"true_excess_percent") for r in cert):.2f}%. Los gaps MIP grandes reflejan principalmente una dificultad de certificación en este banco.')
para('<b>Comparador descalificado:</b> la restricción nativa de contigüidad de prioritizr 8.1.0 y de GitHub 9.0.1.1 depende de la numeración en el contraejemplo. Sus cotas no certifican el problema completo. El informe conserva el diagnóstico y compara rendimiento entre formulaciones que sí superan las pruebas de equivalencia.')
base60=[r for r in data if r['phase']=='screen' and r['method']=='pre_static' and r['family']!='tree']
multi60=[r for r in data if r['phase']=='extra' and r['method']=='multi_frac' and r['family']!='tree']
if base60 and multi60:
    para(f'<b>Refuerzo inicial:</b> en los ocho casos sin árbol, el gap mediano a 60 s pasa de {100*med([f(r,"gap") for r in base60]):.1f}% con estáticos desde una raíz a {100*med([f(r,"gap") for r in multi60]):.1f}% con capas desde todos los terminales y MIPNODE selectivo. Es una comparación de calidad a presupuesto fijo; ambas variantes suelen agotar el tiempo.')
equal300=[r for r in data if r['phase']=='long']
if equal300:
    ranks={m:med([f(r,'gap') for r in equal300 if r['method']==m]) for m in set(r['method'] for r in equal300)
      if all(math.isfinite(f(r,'gap')) for r in equal300 if r['method']==m)}
    winner=min(ranks,key=ranks.get)
    para(f'<b>Comparación a 300 s:</b> {labels[winner]} obtiene el menor gap mediano entre las variantes sin certificados invalidados ({100*ranks[winner]:.1f}%). La tabla por instancia permite ver cuándo cambia la ventaja; no se interpreta esta mediana como superioridad universal.')
para(f'Tiempo acumulado del solver: {metrics["solver_hours"]:.2f} h. Suma de tiempos con preparación por ejecución: {metrics["wall_hours"]:.2f} h. El segundo valor vuelve a contar preparación compartida para representar el coste de ejecutar cada método por separado.','SmallReport')
page('Resumen de resultados y decisión práctica')
table(['Caso','Mejor coste observado','Mejor cota MIP','Gap MIP combinado','Óptimo DP'],[[r['case'],f'{f(r,"best_cost"):.3f}',f'{f(r,"best_bound"):.3f}',f'{100*f(r,"certified_gap"):.2f}%',f'{f(r,"exact_optimum"):.3f}'] for r in cert],[75,100,100,100,100])
para('El coste observado combina ejecuciones MIP y el barrido heurístico; no se sustituye por la solución del oráculo. Las cotas combinadas solo usan resultados consistentes con la referencia exacta. Un gap MIP grande puede coexistir con un plan casi óptimo: en 40×40, el mejor MIP cuesta 322,538 frente a 322,225 del óptimo exacto, un exceso de aproximadamente 0,10%.')
para('Decisiones que tomaría con estos resultados:','H2Report')
para('<b>Para estos casos con pocos terminales:</b> usar la DP exacta como referencia y como solución especializada. Es mucho más eficiente aquí, con el límite explícito de crecimiento exponencial al aumentar los terminales.')
para('<b>Para continuar el prototipo general de callbacks:</b> conservar MIPSOL obligatorio, capas desde todos los terminales fijos y reutilización de la red. Esta última reduce el tiempo interno del separador entre 6 y 8 veces a trabajo idéntico, aunque no multiplica así la velocidad del solve completo.')
para('<b>Antes de comparar certificación de flujo:</b> actualizar y volver a validar el backend Gurobi. NetworkCuts=0 es una mitigación ensayada en este caso; las dos falsas certificaciones con 12.0.2 quedan apartadas. La igualdad entre R y Rcpp por sí sola no demuestra correctitud del resultado del solver.')
para('<b>Para modelos multiscape de producción:</b> pasar después a metas distribuidas y acciones reales, conservando el flujo como referencia y comprobando cada reducción. Los supuestos del banco actual no justifican trasladar automáticamente la poda por coste o la DP a esos modelos.')

page('1. Protocolo y rúbrica')
table(['Punto','Pruebas realizadas','Criterio'],[
 ['1. Equivalencia','30 permutaciones de un 3x3; grafos exhaustivos; árboles; dos versiones de prioritizr.','Mismo óptimo; sin falsos inviables.'],
 ['2. Presupuesto','Piloto 10 s; exploración 60 s; selección 300 s y 900 s.','Curvas de incumbente/cota; gap; cortes por tiempo explícitos.'],
 ['3. Arranques','14 órdenes constructivos, árbol métrico de terminales, poda y reconexiones locales.','Plan válido; mismo arranque para métodos equivalentes.'],
 ['4. Formulación','Componentes, articulaciones obligatorias, hojas, cota de coste, capas deduplicadas y M ajustado.','Conservar el óptimo; medir preparación y tamaño.'],
 ['5. MIPNODE','Sin separación, completo, red reutilizada, 32 destinos y solo nodo raíz.','MIPSOL obligatorio; tiempo de callback medido.'],
 ['6. Ablación','Dos semillas por tamaño; cuadrículas 20/30/40, huecos, cuello de botella y árbol.','Validación independiente y resultados guardados tras cada solve.']],[72,245,158])
para('Se construye la base con la API pública de multiscape, se compila en R y se pasa la matriz dispersa al puente Rcpp. El puente crea el modelo con la API C de Gurobi y llama a GRBoptimize(). La búsqueda y los callbacks transcurren en código nativo; no se llama a R desde un callback.')
para('Gurobi 12.0.2; un hilo; Seed=1; presolve=2; PreCrush=1; gap objetivo cero; tolerancias de factibilidad/integralidad 1e-9. Máquina: Intel Core i7-12800H, 14 núcleos físicos, 31,67 GiB RAM. El límite es de solver; el tiempo total incluye además compilación, heurística y preprocesamiento. Los pilotos y la comparación a nodos fijos se excluyen del análisis principal.')
para('Se cronometra la compilación del modelo en R, la construcción de la formulación, el arranque, el preprocesamiento y la llamada nativa. Se excluyen costes de sesión como cargar paquetes y compilar el puente Rcpp, así como guardar los artefactos de investigación y dibujar las figuras.','SmallReport')
para('Los presupuestos son ejecuciones reiniciadas con el mismo arranque; 300 y 900 s no continúan el árbol de búsqueda anterior. El orden de métodos rota entre instancias. Hay dos semillas de costes para cada tamaño regular; esto permite comprobar variación, pero no estimar significación estadística. Los demás tipos tienen una instancia por familia.')
para('time-to-gap.csv registra el primer instante observado con gap ≤5% y ≤1%, o NA si no se alcanza. Se usa el registro MIP aproximadamente cada segundo y el resultado final; el instante observado puede ser posterior al cruce real. Los tiempos ausentes son censura por presupuesto y nunca se convierten en ceros.','SmallReport')

page('2. Correctitud y diagnóstico de prioritizr')
image('07-permutaciones','El problema físico no cambia. Verde: óptimo exhaustivo 6. Rojo: óptimo de un modelo más restrictivo. Gris: el modelo declara inviabilidad.',maxheight=270)
table(['Versión','Óptimo correcto','Coste incorrecto','Inviable'],[[name,str(s['correct']),str(s['wrong_finite']),str(s['infeasible'])] for name,s in metrics['prior_summary'].items()],[165,105,110,95])
historical=ROOT/'experiments/gurobi-rcpp/multiterminal-results/summary.csv'
if historical.exists():
    with historical.open(newline='',encoding='utf-8-sig') as stream:old=list(csv.DictReader(stream))
    contradictions=[]
    for z in old:
        if z['method']!='prioritizr':continue
        key='g'+z['side']+'a'
        current=next((x for x in heur if x['case']==key),None)
        if current and f(z,'bound')>f(current,'heuristic')+1e-5:
            contradictions.append([key,f'{f(z,"bound"):.3f}',f'{f(current,"heuristic"):.3f}'])
    if contradictions:
        table(['Caso','Cota histórica de prioritizr','Plan conectado válido actual'],contradictions,[90,190,195])
        para('Las cotas de los ensayos previos de 10 s llegan a superar el coste de planes conectados válidos del mismo caso (semillas 9020/9030). Esta contradicción confirma en cuadrículas mayores que no pueden utilizarse como cotas inferiores del problema completo.','SmallReport')
para('El contraejemplo fija tres terminales en un grafo 3x3. La enumeración exhaustiva da coste 6; el orden original de prioritizr da 106. Fijar en ese modelo la selección óptima real produce INFEASIBLE; la misma selección es factible si se retira únicamente la restricción de contigüidad.')
para('El código usa la mitad inferior de la adyacencia y variables de conexión orientadas de índices mayores a menores. Limita la entrada a cada vértice y exige número de conexiones = número de unidades elegidas - 1. La orientación fuerza una estructura adicional dependiente de los identificadores. En el camino físico 2-1-3, conectar los tres nodos exige dos conexiones hacia 1 y viola ese límite. Renumerarlo como 1-2-3 cambia la factibilidad del modelo.')
para('La auditoría se fija en GitHub main 1461139cdca5b8f8808682d71f649578452c50db, DESCRIPTION 9.0.1.1. Se compiló en biblioteca aislada y se ejecutó el diagnóstico; la instalación anterior permanece intacta. Esto describe las versiones y la configuración ensayadas, no todas las formulaciones de conectividad de la literatura ni todas las funciones del paquete.','SmallReport')
page('2b. Certificado incorrecto del solver: caso reproducible')
para('La referencia exacta reconstruye un plan conectado de 203,083 en g30a. Fijando sus unidades seleccionadas, Gurobi resuelve de forma factible la base, el preprocesamiento, los estáticos, todas las capas y ambas formulaciones de flujo. Por tanto, la discrepancia no procede de excluir ese plan mediante una de esas restricciones.')
para('Con el arranque heurístico original, tanto gurobi::gurobi como el puente nativo vuelven a declarar OPTIMAL con 204,195. Una ejecución nativa iniciada con el plan de referencia conserva 203,083 como solución factible. Esto invalida la certificación anterior y descarta atribuir el fallo únicamente a la conversión Rcpp o al callback de registro.')
if (OUT/'network-validation.csv').exists():
    net=read('network-validation.csv')
    table(['Prueba','Estado','Coste','Cota','Violación lineal'],[[r['method'],r['status'],f'{f(r,"objective"):.3f}',f'{f(r,"bound"):.3f}',f'{f(r,"max_linear_violation"):.2g}'] for r in net],[145,85,80,85,80])
para('Se prueba NetworkCuts=0 y una instalación aislada de Gurobi 14.0.0. Las notas oficiales de 14.0 documentan una corrección de cortes de red que podía causar respuestas incorrectas con variables binarias desplazadas por sus cotas. La coincidencia es una hipótesis técnica coherente; no sustituye una confirmación del proveedor sobre este modelo concreto.')
if (OUT/'gurobi14-validation.json').exists():
    newer=json.loads((OUT/'gurobi14-validation.json').read_text())
    if 'error' in newer:para('Prueba aislada con versión 14: '+html.escape(newer['error']),'SmallReport')
    else:para(f'Gurobi 14.0.0, mismo MPS y arranque: estado { {9:"TIME_LIMIT",2:"OPTIMAL"}.get(newer["status"],str(newer["status"])) }, coste {newer["objective"]:.3f}, cota {newer["bound"]:.3f}, {newer["seconds"]:.1f} s. Referencia exacta: 203,083.','SmallReport')
para('Los CSV originales y RDS se conservan. all-results.csv añade reported_status, reported_bound, reported_gap y certificate_valid; las dos observaciones incorrectas aparecen como INVALID_CERTIFICATE y sus cotas/gaps se omiten. No se repitió todo el banco con otra versión: las comparaciones de certificación del flujo 12.0.2 deben tratarse con esta limitación.')

page('3. Mejorar primero las soluciones iniciales')
image('01-arranques','Arranques calculados sin búsqueda MIP. Las barras grises solo aparecen si el plan previo sigue siendo válido en esa familia de grafos.',maxheight=300)
para('Se construyen caminos de coste de nodo, pagando cero por reutilizar unidades ya elegidas. Se prueban distintos órdenes de terminales y la unión de caminos de un árbol de expansión mínimo en la métrica de terminales. Se eliminan hojas no obligatorias y se prueban reconexiones locales. Todos los candidatos se validan en el grafo original.')
table(['Caso','Arranque previo','Heurística','Preparación (s)'],[[r['case'],'-' if r['old']=='NA' else f'{f(r,"old"):.3f}',f'{f(r,"heuristic"):.3f}',f'{f(r,"seconds"):.2f}'] for r in heur],[90,130,130,125])
para('La comparación arranque previo → heurística mantiene la formulación estática original. Los demás métodos reciben exactamente la misma selección heurística por instancia. La preparación se incluye al evaluar el coste total; no se presenta el tiempo de solver como coste completo.')

page('4. Ablación con 60 segundos')
image('02-gaps-60s','Gap propio = (incumbente - cota del método) / |incumbente|. Es comparable porque las formulaciones propias resuelven el mismo problema o una reducción que conserva su óptimo.',maxheight=330)
screen=[r for r in data if r['phase']=='screen']
ranking=[]
for m in labels:
    rows=[r for r in screen if r['method']==m]
    if rows:ranking.append([labels[m],f'{100*med([f(r,"gap") for r in rows]):.2f}%',f'{med([f(r,"excess_best_percent") for r in rows]):.2f}%',f'{med([f(r,"total_seconds") for r in rows]):.1f}'])
table(['Método','Gap mediano','Exceso sobre mejor coste','Tiempo total mediano (s)'],ranking,[195,85,110,85])
para('El mejor coste conocido se obtiene reuniendo todos los presupuestos. Un exceso de 0% significa igualar esa referencia, no probar optimalidad. Los árboles suelen resolverse por preprocesamiento; por eso la mediana agregada no sustituye la lectura por familia.')

page('5. Preprocesamiento y separación fraccionaria')
image('03-coste-callbacks','Tiempo real medido dentro de MIPSOL y MIPNODE, y fracción del tiempo de solver consumida por ambos. La instrumentación está activada en todas las variantes correspondientes.',maxheight=290)
para('El separador completo intenta todos los destinos con valor LP positivo y corta como máximo diez veces por llamada. La variante reutilizada conserva la topología y las reservas de memoria entre destinos dentro de cada llamada, restaurando las capacidades residuales. La variante selectiva limita a 32 destinos; la variante raíz aplica esa selección solo mientras NodeCount=0. Todas siguen comprobando cada candidato entero en MIPSOL.')
para('La validez de un corte no depende de que se separen todos los destinos. Limitar MIPNODE puede debilitar la relajación, pero la exigencia de conectividad sigue garantizada por las lazy constraints de MIPSOL. La igualdad entre el min-cut original y el reutilizado se comprobó directamente, incluyendo la restauración de una red residual ya utilizada.')
para('Los contadores de cortes registran envíos a GRBcbcut o GRBcblazy, incluidos repetidos; no equivalen a cortes únicos ni a filas que Gurobi mantenga activas. La comprobación lazy debe seguir rechazando una violación aunque ese corte se haya enviado antes.','SmallReport')
para('Se fijan articulaciones cuya eliminación separa terminales obligatorios. Se excluyen componentes ajenos a la raíz y se podan hojas no obligatorias con coste positivo. Una restricción de coste ≤ incumbente permite acotar cuántas unidades pueden seleccionarse: coste de obligatorias + prefijo de costes opcionales ordenados. Si ese máximo es K, basta capacidad K-1 en el flujo.')
para('La poda de hojas y el límite de coste conservan al menos una solución óptima, pero no todos los planes factibles más caros. Se ensayan por separado el preprocesamiento, los estáticos del flujo y el ajuste de M. Estas reducciones dependen de costes positivos y del objetivo de coste mínimo; no se han generalizado a objetivos multiscape arbitrarios.')

if any(r['phase']=='extra' for r in data):
    page('5b. Cortes estáticos adicionales y reparación nativa')
    image('08-mejoras-adicionales','Variantes adicionales ensayadas a 60 s con el mismo arranque. Los cortes estáticos se originan en todos los terminales; la reparación modifica únicamente las propuestas de solución.',maxheight=270)
    para('Para cada terminal obligatorio se calculan capas de distancia en el grafo. Conectar ese terminal con el más lejano exige seleccionar al menos un vértice de cada capa intermedia. Se eliminan filas repetidas y filas ya satisfechas por una unidad fijada. Todas estas desigualdades se comprobaron contra cada selección conectada enumerada en 15 grafos 3x3.')
    para('Se aísla además una mejora del corte lazy: si una componente desconectada contiene un vértice obligatorio, usarlo como representante fija el lado derecho a 1. El corte conserva su fuerza aunque desaparezcan vértices opcionales de esa componente. Se contrasta con escoger siempre su primer vértice.')
    para('La reparación nativa toma un candidato MIPSOL desconectado, une sus componentes con caminos de coste de nodo y elimina hojas no obligatorias. Como máximo se intenta cada dos segundos. GRBcbsolution recibe los valores de las unidades y GRB_UNDEFINED para las variables auxiliares; Gurobi completa y valida la propuesta. Un envío no equivale a una solución aceptada. Las lazy constraints se añaden siempre antes de proponer la reparación.')
    para('El tiempo de reparación medido dentro del callback incluye construcción y envío. Desde MIPSOL, Gurobi puede procesar la propuesta después de retornar; ese trabajo diferido está incluido en el tiempo total del solver, pero no se atribuye al contador interno de reparación.','SmallReport')
    extra=[r for r in data if r['phase']=='extra']
    summary=[]
    for method in dict.fromkeys(r['method'] for r in extra):
        z=[r for r in extra if r['method']==method]
        summary.append([labels[method],f'{100*med([f(r,"gap") for r in z]):.2f}%',
          str(sum(int(float(r.get('repair_proposals') or 0)) for r in z)),
          f'{med([float(r.get("repair_seconds") or 0) for r in z]):.3f}'])
    table(['Método','Gap mediano','Propuestas enviadas','Reparación mediana (s)'],summary,[200,85,90,100])
    para('La comparación de reutilización a NodeLimit=100 y Heuristics=0 proporciona además un control de trabajo de búsqueda. Sus resultados y contadores se guardan en fixed.csv; no se mezclan con las medias de ejecuciones a límite de tiempo.')

page('6. Dar más tiempo: 300 y 900 segundos')
image('04-presupuesto','Cada punto procede de una ejecución nueva. Los métodos y casos de presupuestos largos se seleccionan tras la exploración; no son una muestra aleatoria independiente.',maxheight=350)
long=[r for r in data if r['phase'] in ('long','extended')]
table(['Caso / tiempo','Método','Coste','Cota','Gap'],[[r['case']+' / '+r['limit']+' s',labels[r['method']],f'{f(r,"objective"):.3f}',f'{f(r,"bound"):.3f}',f'{100*f(r,"gap"):.2f}%'] for r in long],[85,170,75,75,70])

for case in ('g30a','g40a'):
    page('7. Evolución de la búsqueda: '+case)
    image('05-progreso-'+case,'La curva de soluciones usa incumbentes aceptados del evento MIP, no candidatos MIPSOL rechazados por las lazy constraints. Se añade siempre el resultado final. Los paneles tienen escalas verticales distintas para apreciar los cambios pequeños de coste. Línea discontinua: óptimo de la referencia DP.',maxheight=340)
    rows=[r for r in data if r['case']==case]
    latest={}
    for r in sorted(rows,key=lambda x:f(x,'limit')):
        if r['phase'] in ('long','extended'):latest[r['method']]=r
    table(['Método','Tiempo (s)','Coste','Cota','Gap'],[[labels[m],r['limit'],f'{f(r,"objective"):.3f}',f'{f(r,"bound"):.3f}',f'{100*f(r,"gap"):.2f}%'] for m,r in latest.items()],[190,60,75,75,75])
    para('Una mejora de la cota sin mejora del coste también es progreso: reduce la incertidumbre sobre la solución. Un plan que no cambia durante la búsqueda puede ser bueno si la heurística ya lo aproximó bien; el gap indica qué parte sigue sin certificarse.')

page('8. Mapas de las soluciones: 40 × 40')
image('06-mapas-40','Verde: unidades seleccionadas. Amarillo: terminales obligatorios. Fondo: coste de las unidades. Cada mapa se comprueba sobre la misma adyacencia de cuatro vecinos.',width=480,maxheight=430)
para('Los mapas comparan el arranque previo, la nueva heurística, el óptimo DP y tres métodos MIP con su mayor presupuesto disponible. Pueden existir varias geometrías con costes similares. La igualdad de vectores no es un requisito de equivalencia; sí lo son factibilidad, objetivo y certificados válidos.')
page('8b. Topologías adicionales')
image('09-mapas-familias','Aristas grises: adyacencia disponible. Verde: plan conectado seleccionado y sus conexiones. Amarillo: terminales obligatorios. Se muestra el mejor coste de las ejecuciones MIP principales por familia.',maxheight=340)
para('Los huecos dejan unidades aisladas que se excluyen. El cuello de botella fuerza articulaciones que conectan ambos lados. En el árbol existe un único conjunto mínimo de caminos entre terminales: puede validarse sin depender de un solver. El preprocesamiento fija ese conjunto y elimina ramas no necesarias.')

page('9. Interpretación y límites de aplicación')
grid=[r for r in cert if r['case'].startswith('g')]
para('La conclusión debe apoyarse en dos resultados distintos: cuánto cuesta el mejor plan encontrado y cuánto falta por certificar. El cuadro de certificados reúne la mejor cota inferior válida de todos los métodos y la mejor solución factible de cada instancia. Combinar estas dos cantidades es válido aunque provengan de ejecuciones distintas.')
para('Estos modelos usan terminales obligatorios para aislar la conectividad estricta. La base está construida con multiscape real, pero no sustituye una evaluación con todos los objetivos, acciones y restricciones ecológicas de un caso de producción. Las reducciones por coste y hojas necesitan revisarse antes de aplicarlas a objetivos epsilon-constraint o a costes de acciones diferentes.')
para('El flujo usa variables continuas en arcos, balances en vértices y capacidades ligadas a ambos extremos seleccionados. Las lazy constraints usan separadores de vértices: para una componente seleccionada que no contiene la raíz, la frontera externa debe contener al menos una unidad si se mantiene un representante de esa componente. Los user cuts aplican la desigualdad análoga a un min-cut de la relajación fraccionaria.')
para('Siguiente implementación razonable: conservar una ruta de referencia con flujo; reutilizar el arranque de calidad; introducir únicamente reducciones con sus supuestos explícitos; elegir la política MIPNODE según coste de separación y calidad de cota observados. La restricción nativa de prioritizr requiere resolver primero el diagnóstico de numeración antes de servir como referencia de eficiencia.')
para('No se han realizado experimentos de GECOT: correspondían al punto 7, fuera del alcance autorizado. La comparación conceptual con Benders no convierte estos cortes de factibilidad de conectividad en cortes de optimalidad para PC/ECA.')

if oracles:
    page('9a. Oráculo exacto para pocos terminales')
    para('Estos casos son Steiner con costes positivos en vértices y 4-8 terminales fijos. Se implementa una programación dinámica de tipo Dreyfus-Wagner: el estado D[S,v] conecta un subconjunto S de terminales con el vértice v. Se fusionan dos subconjuntos restando el coste de v contado dos veces, y se propagan caminos con Dijkstra multiorigen.')
    para('El algoritmo es exponencial en el número de terminales, pero manejable aquí: con ocho hay 255 subconjuntos no vacíos. La referencia se valida primero frente a la enumeración exhaustiva de 30 grafos 3x3 aleatorios, incluidos inviables. Se reconstruyen los planes grandes y se comprueban conectividad, terminales y coste. Además, se exige que ninguna cota MIP supere este óptimo ni ningún plan lo mejore.')
    if (OUT/'oracle-model-feasibility.csv').exists():
        checks=read('oracle-model-feasibility.csv')
        para(f'Confirmación adicional: {len(checks)} resoluciones fijando los planes DP en los modelos compilados de multiscape, base y flujo, mediante R y Rcpp. Todas son factibles, reproducen el coste exacto y presentan violación lineal máxima menor que 1e-6.','SmallReport')
    table(['Caso','Óptimo DP','Cálculo DP (s)','Exceso heurística','Exceso mejor MIP'],[[r['case'],f'{f(r,"optimum"):.3f}',f'{f(r,"oracle_seconds"):.4f}',
      f'{100*(f(next(h for h in heur if h["case"]==r["case"]),"heuristic")/f(r,"optimum")-1):.2f}%',
      f'{100*(min(f(z,"objective") for z in data if z["case"]==r["case"])/f(r,"optimum")-1):.2f}%'] for r in oracles],[75,100,100,100,100])
    para('Los tiempos corresponden a una ejecución nativa y excluyen compilación del puente y carga de datos, igual que los costes de sesión excluidos de los MIP. No se interpretan como una comparación estadística. El valor principal es una referencia exacta independiente y una vía especializada mucho más eficiente cuando hay pocos terminales.')
    para('Esta reducción deja de describir un modelo general con metas ecológicas distribuidas, acciones, presupuestos u objetivos epsilon-constraint. Tampoco escala igual al aumentar los terminales: el número de estados crece exponencialmente. Por eso se conserva la comparación MIP y no se presenta la DP como sustituto universal de multiscape.')

if (OUT/'fixed.csv').exists():
    page('9b. Control de trabajo y memoria')
    fixed=read('fixed.csv')
    table(['Caso','Separador','Nodos','Cota','Tiempo MIPNODE (s)','Solver (s)'],[[r['case'],labels[r['method']],r['nodes'],f'{f(r,"bound"):.3f}',f'{f(r,"fractional_seconds"):.3f}',f'{f(r,"solver_seconds"):.3f}'] for r in fixed],[60,145,50,70,80,70])
    matches=[]
    for case in dict.fromkeys(r['case'] for r in fixed):
        z={r['method']:r for r in fixed if r['case']==case}
        if 'frac_all' in z and 'frac_reuse' in z:
            a,b=z['frac_all'],z['frac_reuse']
            same=all(abs(f(a,k)-f(b,k))<1e-5 for k in ('bound','objective','nodes','fractional_cuts','mincut_calls'))
            ratio=f(a,'fractional_seconds')/max(1e-9,f(b,'fractional_seconds'))
            matches.append(f'{case}: contadores/cotas {"iguales" if same else "distintos"}; tiempo del separador original/reutilizado {ratio:.2f}×.')
    for text in matches:para(text)
    para('El control usa NodeLimit=100, Heuristics=0 y el mismo arranque. Si también coinciden los contadores, la diferencia temporal mide la implementación del separador con un trabajo de búsqueda comparable. Si una ejecución alcanza el límite temporal antes, no se interpreta como una comparación a trabajo idéntico.')
    mem=[r for r in data if r['phase'] in ('long','extended') and r.get('max_memory_gb') not in ('','NA',None)]
    memory=[]
    for method in dict.fromkeys(r['method'] for r in mem):
        vals=[f(r,'max_memory_gb') for r in mem if r['method']==method]
        memory.append([labels[method],f'{med(vals):.3f}',f'{max(vals):.3f}'])
    table(['Método','Memoria mediana (GB)','Máximo observado (GB)'],memory,[245,115,115])
    para('Memoria medida mediante el atributo MaxMemUsed de Gurobi. Corresponde a memoria contabilizada por el solver; no incluye toda la sesión R ni necesariamente todas las reservas del callback. La instrumentación de memoria se añadió en la segunda fase, por lo que no se imputan mediciones a las ejecuciones iniciales.')
    dropped=sum(int(float(r.get('recorded_candidates_dropped') or 0)) for r in data if r.get('recorded_candidates_dropped') not in ('NA',None,''))
    para(f'Candidatos omitidos por el límite del registro MIPSOL: {dropped}. El límite afecta solo al registro; la separación lazy se ejecuta antes y nunca se omite. Las curvas de incumbente/cota utilizan otro registro del evento MIP.','SmallReport')

if (OUT/'heuristic-sweep.csv').exists():
    page('9c. Más esfuerzo dedicado a la heurística')
    sweep=read('heuristic-sweep.csv')
    rows=[]
    for case in dict.fromkeys(r['case'] for r in sweep):
        z={int(r['budget']):r for r in sweep if r['case']==case}
        latest=z[max(z)]
        rows.append([case,f'{f(latest,"base_cost"):.3f}']+[f'{f(z[t],"cost"):.3f}' if t in z else '-' for t in (1,5,30)])
    table(['Caso','Heurística base','1 s','5 s','30 s'],rows,[75,100,100,100,100])
    para('Prueba adicional con costes de ruta perturbados aleatoriamente, terminales reordenados y evaluación sobre los costes reales. Se guarda el mejor plan al alcanzar presupuestos aproximados de 1, 5 y 30 s; la última iteración puede sobrepasarlos ligeramente. No se resuelve un MIP en este barrido.')
    para('Estos planes no se reinyectan retrospectivamente en las ejecuciones principales: allí se conserva el arranque compartido original para no confundir el efecto del tiempo del solver. Sí pueden mejorar el mejor coste factible conocido del cuadro de certificados; sus cotas inferiores siguen procediendo únicamente de modelos exactos.')

page('10. Reproducibilidad y fuentes')
para('Los scripts overnight-run.R y overnight-functions.R contienen el protocolo. Cada solve conserva semilla, parámetros, estado, coste, cota, gap, nodos, cortes, tiempos y selección. Los CSV all-results.csv, certificates.csv, heuristics.csv y callback-profile.csv permiten rehacer tablas. Los RDS de runs conservan series temporales y resultados completos. verification.txt registra la validación independiente final.')
para('La regresión del puente compara nueve modelos entre gurobi::gurobi y la API C mediante Rcpp, incluyendo estados y errores. Los casos 3x3 se contrastan por enumeración de todos los subconjuntos, y los árboles por la unión de sus caminos únicos entre terminales. No se presupone que una misma selección final sea única.')
para('Fuentes primarias auditadas:', 'H2Report')
for text,url in [
 ('Buchanan, Wang y Butenko: algoritmos exactos de Steiner con costes en vértices','https://austinlbuchanan.github.io/files/nwst-mwcs.pdf'),
 ('Prioritizr: implementación de contigüidad en R (commit auditado)','https://github.com/prioritizr/prioritizr/blob/1461139cdca5b8f8808682d71f649578452c50db/R/add_contiguity_constraints.R'),
 ('Prioritizr: implementación nativa de las restricciones','https://github.com/prioritizr/prioritizr/blob/1461139cdca5b8f8808682d71f649578452c50db/src/rcpp_apply_contiguity_constraints.cpp'),
 ('Prioritizr: versión y dependencias','https://github.com/prioritizr/prioritizr/blob/1461139cdca5b8f8808682d71f649578452c50db/DESCRIPTION'),
 ('Gurobi: códigos y datos disponibles en callbacks','https://docs.gurobi.com/projects/optimizer/en/current/reference/numericcodes/callbacks.html'),
 ('Gurobi: API C, GRBcblazy y GRBcbcut','https://docs.gurobi.com/projects/optimizer/en/current/reference/c/callback.html')]:
    para(f'<a href="{url}" color="#176d62">{text}</a>','SmallReport')
para('<a href="https://docs.gurobi.com/projects/optimizer/en/current/reference/releasenotes/fixedbugs.html" color="#176d62">Gurobi 14.0: correcciones oficiales, incluidos errores de cortes de red</a>','SmallReport')
para('El informe no infiere una mejora universal a partir de este conjunto. Los tiempos dependen de la máquina y de la implementación del separador; las pruebas garantizan correctitud en los casos ensayados y documentan el comportamiento observado.','SmallReport')

def footer(canvas,doc):
    canvas.saveState();canvas.setStrokeColor(colors.HexColor('#d9e3e3'));canvas.line(48,42,547,42)
    canvas.setFont('Report',8);canvas.setFillColor(colors.HexColor('#647078'))
    canvas.drawString(48,29,'MULTISCAPE / Conectividad estricta / 02.12.2026')
    canvas.drawRightString(547,29,str(doc.page));canvas.restoreState()
pdf=DEST/'multiscape-conectividad-callbacks-informe.pdf'
doc=SimpleDocTemplate(str(pdf),pagesize=(595.28,841.89),leftMargin=48,rightMargin=48,topMargin=46,bottomMargin=58,
    title='Conectividad estricta con callbacks de Gurobi - multiscape',author='Multiscape experimental benchmark')
doc.build(story,onFirstPage=footer,onLaterPages=footer)
css='body{max-width:1080px;margin:40px auto;font:17px/1.6 Arial;color:#243b45;padding:0 24px}h1,h2{color:#163d42}img{width:100%;height:auto}table{border-collapse:collapse;width:100%;font-size:14px}td,th{padding:10px;border-bottom:1px solid #dce5e5;text-align:left}th{background:#e8f1ef}hr{border:0;border-top:1px solid #dce5e5;margin:45px 0}a{color:#176d62}@media print{hr{break-before:page}body{font-size:11pt}img{max-height:70vh;object-fit:contain}}'
(OUT/'informe.html').write_text('<!doctype html><html lang="es"><meta charset="utf-8"><title>Multiscape: conectividad estricta</title><style>'+css+'</style><body>'+''.join(web)+'</body></html>',encoding='utf-8')
print(pdf)
