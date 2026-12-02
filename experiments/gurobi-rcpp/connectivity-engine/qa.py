from pathlib import Path
import json,shutil,subprocess,hashlib,os
from pypdf import PdfReader
from PIL import Image,ImageDraw,ImageFont
root=Path(__file__).resolve().parents[3]
def configured_path(name,default):
 p=Path(os.environ.get(name) or default)
 return p if p.is_absolute() else root/p
default_results=root/'experiments/gurobi-rcpp/connectivity-validation-results'
results=configured_path('MULTISCAPE_CONNECTIVITY_RESULTS',default_results)
pdf=configured_path('MULTISCAPE_CONNECTIVITY_PDF',root/'output/pdf/multiscape-motor-conectividad-validacion.pdf' if results==default_results else results/'informe.pdf')
out=root/'tmp/pdfs/connectivity-validation';out.mkdir(parents=True,exist_ok=True)
reader=PdfReader(pdf);pages=len(reader.pages)
subprocess.run([shutil.which('pdftoppm'),'-scale-to','1600','-png',str(pdf),str(out/'page')],check=True)
font=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',18)
for batch in range(0,pages,6):
 sheet=Image.new('RGB',(1260,1230),'#e8ebee');draw=ImageDraw.Draw(sheet)
 for j,i in enumerate(range(batch+1,min(batch+7,pages+1))):
  im=Image.open(out/f'page-{i:0{len(str(pages))}d}.png').convert('RGB');im.thumbnail((400,565))
  x=15+(j%3)*420;y=35+(j//3)*610;sheet.paste(im,(x,y));draw.text((x,y-25),f'Pagina {i}',font=font,fill='#163d42')
 sheet.save(out/f'contact-{batch//6+1}.png')
texts=[p.extract_text() or '' for p in reader.pages]
result={'pages':pages,'characters_per_page':[len(t) for t in texts],
 'short_pages':[i+1 for i,t in enumerate(texts) if len(t)<150],
 'replacement_characters':sum(t.count('\ufffd') for t in texts),'pdf_sha256':hashlib.sha256(pdf.read_bytes()).hexdigest()}
(out/'qa-summary.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
(out/'text.txt').write_text('\n\n'.join(f'PAGE {i+1}\n{t}' for i,t in enumerate(texts)),encoding='utf-8')
print(json.dumps(result))
