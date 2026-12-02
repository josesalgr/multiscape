"""Report the native formulation audit separately from exact performance tests."""
from pathlib import Path
import csv,json,html
from reportlab.platypus import SimpleDocTemplate,Paragraph,Spacer,Image,Table,TableStyle,PageBreak
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet,ParagraphStyle
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from PIL import Image as PILImage
root=Path(__file__).resolve().parents[3];out=root/'experiments/gurobi-rcpp/prioritizr-results'
def read(name):
 with (out/name).open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
metrics=json.loads((out/'metrics.json').read_text());summary=read('summary.csv');audit=read('audit-summary.csv')
def row(case,method):return next(r for r in summary if r['case']==case and r['method']==method)
def value(case,method):return float(row(case,method)['median_total_seconds'])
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
 t.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#e5efeb')),('ROWBACKGROUNDS',(0,1),(-1,-1),[colors.white,colors.HexColor('#f6f8fa')]),('VALIGN',(0,0),(-1,-1),'TOP'),('TOPPADDING',(0,0),(-1,-1),6),('BOTTOMPADDING',(0,0),(-1,-1),6)]))
 story.extend([t,Spacer(1,10)])
 web.append('<table>'+''.join('<tr>'+''.join(f'<td>{html.escape(str(c))}</td>' for c in r)+'</tr>' for r in rows)+'</table>')
def fig(file,caption):
 path=out/'figures'/file
 with PILImage.open(path) as im:w,h=im.size
 story.extend([Image(str(path),width=505,height=505*h/w),Spacer(1,7)]);p(caption,'Small')
 web.append(f'<img src="figures/{file}" alt="{html.escape(caption)}">')
labels={'multiscape_flow':'Multiscape / flujo','multiscape_callbacks':'Multiscape / callbacks','prioritizr_native':'Prioritizr nativo','prioritizr_flow':'Prioritizr / flujo*','prioritizr_callbacks':'Prioritizr / callbacks*'}
commit=metrics['commit'];base=f'https://github.com/prioritizr/prioritizr/blob/{commit}/'

p('Prioritizr y callbacks<br/>Conectividad, acciones y carbono','Cover')
p('Comparación del mismo ejercicio multiobjetivo. 2 de diciembre de 2026.','Small')
p('<b>Sí merece la pena estudiar callbacks:</b> sobre el mismo modelo base compilado por prioritizr, la conectividad exacta mediante callbacks alcanza los mismos óptimos que flujo y reduce tiempos en las cuadrículas de 64 unidades. En el recorte fácil de Meseta las diferencias de resolución son pequeñas.')
p('<b>La implementación nativa requiere una distinción:</b> add_contiguity_constraints() construye restricciones estáticas. En esta versión, los ensayos muestran que excluye planes físicamente conectados y que el resultado depende del orden de unidades/acciones. Sus tiempos se presentan como diagnóstico, fuera de la clasificación de formulaciones equivalentes.')
table([['Caso','Prioritizr / flujo*','Prioritizr / callbacks*'],
 *[[case,f'{value(case,"prioritizr_flow"):.2f} s',f'{value(case,"prioritizr_callbacks"):.2f} s'] for case in ('sim64_t30','sim64_t70','meseta100')]], [185,160,160])
p('Mediana del tiempo total del recorrido por semilla: cinco ε en cada cuadrícula y tres en Meseta; tres semillas. * Sustituciones experimentales de la conectividad sobre el modelo de prioritizr, no opciones integradas en el paquete. Compilación y preparación común se registran aparte.','Small')
p(f'<b>{metrics["total_runs"]} optimizaciones comparadas</b>: {metrics["exact_replacement_runs"]} con formulaciones exactas, de las que {metrics["exact_same_optimum"]} recuperan el óptimo de referencia; {metrics["native_runs"]} con la contigüidad nativa. Se añaden 1.184 comprobaciones de planes fijados en la formulación nativa y 888 en sus reemplazos exactos.')
p(f'Versión instalada desde GitHub: prioritizr {metrics["prioritizr_version"]}, commit {commit[:7]}. Las 230 comparaciones se resuelven con Gurobi nativo {metrics["gurobi"]}, un hilo.','Small')

page();title('1. Qué hace prioritizr')
p('El código revisado añade variables binarias para conexiones y filas que enlazan esas conexiones con las asignaciones de unidades a zonas. Después, su vía Gurobi llama a gurobi::gurobi(model, params). No hay separación dinámica de conectividad en MIPSOL/MIPNODE en esa vía.')
p('Las ideas principales son: una conexión activa requiere asignaciones activas en sus extremos; cada asignación admite a lo sumo una conexión entrante; y el número total de conexiones activas debe ser el número de asignaciones seleccionadas menos uno. La matriz de adyacencia se reduce al triángulo inferior antes de construirlas. En el caso multizona, el bucle también utiliza un orden entre zonas.')
p('Esto restringe qué orientaciones de las conexiones pueden emplearse. Los ensayos de la página siguiente muestran que un plan conectado puede quedar excluido por esa construcción. La conectividad deseada depende de las aristas físicas y de las asignaciones, por lo que cambiar los índices internos debería conservar su factibilidad.')
p('Nuestros callbacks generan separadores solo cuando son necesarios: MIPSOL rechaza candidatos desconectados con lazy constraints y MIPNODE añade cortes válidos sobre soluciones fraccionarias. Ambos enfoques siguen utilizando el motor MILP y los cortes internos de Gurobi.')
table([['Pieza','Dónde se ejecuta'],['Compilador prioritizr','R y Rcpp: construye la matriz del modelo.'],['Contigüidad nativa','Variables/filas estáticas antes de optimizar.'],['Callbacks del experimento','C++ dentro de la optimización; sin llamadas a R en el callback.'],['Gurobi','Mismo backend nativo 14 en todos los modelos comparados.']],[145,360])
p('La diferencia relevante es la formulación y cuándo se añaden las restricciones. Compilar con Rcpp no convierte por sí solo el algoritmo de optimización en uno diferente.')
p(f'Fuentes verificadas: <a href="{base}R/add_contiguity_constraints.R">add_contiguity_constraints.R</a>, <a href="{base}src/rcpp_apply_contiguity_constraints.cpp">rcpp_apply_contiguity_constraints.cpp</a> y <a href="{base}R/add_gurobi_solver.R">add_gurobi_solver.R</a>.','Small')

page();title('2. Antes de medir: comprobar equivalencia')
p('Se enumeran las 729 asignaciones del caso de seis unidades y dos acciones. 296 cumplen simultáneamente las metas, presupuesto, raíz y conectividad. Para cada una se fijan las decisiones de acciones y se deja que Gurobi determine la factibilidad de las variables auxiliares.')
fig('counterexample.png','Mismo plan físico y mismas acciones. Los números son índices internos de unidades; al invertirlos, la formulación nativa cambia su respuesta. Azul: protect; verde: restore; gris: no seleccionado. Estrella: raíz obligatoria.')
table([['Orden','Planes admitidos','Planes válidos rechazados'],
 *[[r['permutation'],f'{r["admitted"]}/296',r['rejected']] for r in audit]],[205,150,150])
p('La variante sin conectividad, la variante con flujo exacto y la variante con callbacks admiten los 296 planes cada una: 888 comprobaciones correctas. En las soluciones devueltas por la formulación nativa se verifica igualmente la conectividad física; el problema detectado es la exclusión de alternativas válidas.')
p('El reproductor tiny-reproducer.rds y reproduce.R fijan un plan concreto para repetir la diferencia sin utilizar los cronometrajes ni una frontera aproximada. El resultado se refiere a esta función, versión y configuración; no es una auditoría de todas las formulaciones de prioritizr.','Small')
p('Además, minimal-public-reproducer.R reproduce el cambio INFEASIBLE → OPTIMAL con solo dos unidades vecinas, dos zonas y la API pública solve(force = TRUE). Esta comprobación adicional usa el paquete R Gurobi 12.0.2 instalado y está fuera de los tiempos comparados con Gurobi 14. public-reproducer.csv conserva ambos resultados.','Small')

page();title('3. Comparación de tiempo que sí es equivalente')
fig('timings.png','M: compilador multiscape. P: compilador prioritizr. Flujo* y callbacks* son reemplazos experimentales exactos. La contigüidad nativa queda fuera de esta clasificación porque los ensayos muestran que resuelve un conjunto factible más restringido.')
rows=[['Caso','M / flujo','M / callbacks','P / flujo*','P / callbacks*']]
for case in ('sim64_t30','sim64_t70','meseta100'):
 rows.append([case,*[f'{value(case,m):.2f} s' for m in ('multiscape_flow','multiscape_callbacks','prioritizr_flow','prioritizr_callbacks')]])
table(rows,[105,100,100,100,100])
p('Los cuatro brazos exactos conservan las mismas metas, acciones, presupuesto, raíz y umbrales de carbono. El modelo multizona de prioritizr permite como máximo una acción por unidad. Para los reemplazos se añaden indicadores de selección enlazados con la suma de las acciones, y sobre ellos se aplica flujo o separación de conectividad.')
p('Se usan las mismas instancias y umbrales de la prueba anterior: tiny6; Sim64 con metas 30%/70%, dos acciones y carbono sintético; y Meseta100 con dos especies, cuatro acciones y CARBON original binario. Los costes de Meseta son penalizaciones y su presupuesto es 90.')
p('Todas las llamadas pasan por el mismo puente nativo Gurobi 14 para controlar la versión del solver. Esto conserva la matriz compilada por prioritizr, pero no mide el tiempo completo de su función pública solve(). Se registran por separado la compilación, tamaño del modelo y tiempo de resolución.')
p(f'Presupuesto nominal: 20 s por llamada, descontando preparación del ε y del inicio. Se reutiliza solo el inicio propio de cada brazo y rota el orden de ejecución. Desbordamientos observados en este bloque: {metrics["overshoots"]}.','Small')

page();title('4. Qué devuelve la contigüidad nativa')
fig('admissibility.png','Izquierda: admisibilidad de los mismos 296 planes conectados al cambiar solo índices o etiquetas. Derecha: clasificación de las 46 optimizaciones con la contigüidad nativa frente al óptimo del problema deseado.')
table([['Resultado nativo','Número de llamadas'],['Mismo coste óptimo',metrics['native_same_optimum']],
 ['Óptimo de su modelo, pero coste superior',metrics['native_higher']],
 ['Infeasible pese a existir un plan del problema deseado',metrics['native_false_infeasible']]], [385,120])
p('Un OPTIMAL de Gurobi certifica la matriz que ha recibido. Si esa matriz excluye planes conectados legítimos, el certificado puede ser correcto para esa matriz y aun así no ser el óptimo del problema de conectividad que queríamos representar.')
p('Por eso no interpreto un tiempo pequeño de la contigüidad nativa como una victoria de rendimiento. Primero debe verificarse la correspondencia entre su conjunto factible y el problema deseado. Las formulaciones de flujo/callbacks se contrastan con los óptimos independientes del caso pequeño y con las referencias certificadas de los otros casos.')
p('No se modificó ni se corrigió el código de prioritizr para obtener estos resultados. La matriz multizona usa unos en todas las entradas de la relación entre zonas para pedir conectividad de la unión de acciones; la identidad por defecto impondría un problema distinto por zona.','Small')

page();title('5. Fronteras y mapas')
fig('frontiers.png','Puntos de la semilla 1: flujo exacto, callbacks exactos y contigüidad nativa. Las líneas ayudan a leer los puntos y no representan soluciones intermedias. Las repeticiones se conservan en CSV; no se ha enumerado la frontera completa de los casos grandes.')
fig('maps.png','Umbral intermedio de Sim64; arriba metas 30%, abajo 70%. Columnas: contigüidad nativa, flujo exacto* y callbacks exactos*. Azul: protect; verde: restore. Los costes y conectividad se recalculan a partir de las tablas originales.')

page();title('6. Recomendación para multiscape')
p('<b>Los callbacks merecen continuar:</b> la mejora aparece también al mantener el compilador de prioritizr y cambiar únicamente la conectividad exacta de flujo a callbacks. Ese control ayuda a atribuir la diferencia a la formulación y separación, no solo al frontend que construye el modelo.')
p('<b>Conservaría flujo como referencia:</b> proporciona un control de corrección y, en casos fáciles como el recorte de Meseta, el coste absoluto de resolver ya es muy bajo. Las diferencias de centésimas de segundo no justifican una conclusión general sobre escalabilidad.')
p('<b>Revisaría la contigüidad nativa antes de usarla como benchmark:</b> el reproductor muestra una dependencia del orden y exclusión de planes conectados. Esto debe resolverse o delimitarse antes de comparar su velocidad con una conectividad exacta general.')
p('<b>La prueba no obliga a cambiar de paquete:</b> el prototipo muestra que un modelo compilado por prioritizr puede enviarse al puente con callbacks. Es una integración experimental, no una característica disponible al activar una opción del solver R de prioritizr.')
p('Limitaciones: tres semillas por escenario, cuadrículas de 64 unidades y un recorte de 100 unidades con dos especies. Una acción por unidad, sin acciones concurrentes, buffers ni decisiones temporales. No se comparan todos los solvers ni el coste completo de las interfaces públicas. No hay un DP multiobjetivo en este experimento.')
p('Archivos: runs.csv, summary.csv, setup-times.csv, fixed-plan-audit.csv, exact-replacement-audit.csv, tiny-reproducer.rds, scripts de construcción/reproducción y cinco figuras. Todos los planes devueltos se verifican contra el problema original y los residuos de la matriz enviada al solver.','Small')

def footer(canvas,doc):
 canvas.setFont('Text',8);canvas.setFillColor(colors.HexColor('#52615c'))
 canvas.line(44,40,551,40);canvas.drawString(44,27,'Multiscape / prioritizr | Conectividad y callbacks | 02-12-2026');canvas.drawRightString(551,27,str(doc.page))
dest=root/'output/pdf/multiscape-prioritizr-callbacks-comparacion.pdf'
SimpleDocTemplate(str(dest),pagesize=(595.28,841.89),leftMargin=44,rightMargin=44,topMargin=43,bottomMargin=54).build(story,onFirstPage=footer,onLaterPages=footer)
css='body{max-width:1080px;margin:40px auto;font:17px/1.6 Arial;color:#243b35;padding:0 24px}img{width:100%;height:auto}table{border-collapse:collapse;width:100%;font-size:15px}td{padding:10px;border-bottom:1px solid #dce5e0}tr:first-child{background:#e5efeb;font-weight:bold}hr{margin:45px 0;border:0;border-top:1px solid #d9e3df}'
(out/'informe.html').write_text('<!doctype html><html lang="es"><meta charset="utf-8"><title>Prioritizr y callbacks</title><style>'+css+'</style><body>'+''.join(web)+'</body></html>',encoding='utf-8')
print(dest)
