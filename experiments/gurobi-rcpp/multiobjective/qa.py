"""Render every PDF page and create contact sheets for visual inspection."""
from pathlib import Path
import json,shutil,subprocess,hashlib
from pypdf import PdfReader
from PIL import Image,ImageDraw,ImageFont
root=Path(__file__).resolve().parents[3]
pdf=root/'output/pdf/multiscape-multiobjetivo-callbacks-informe.pdf'
out=root/'tmp/pdfs/multiobjective';out.mkdir(parents=True,exist_ok=True)
reader=PdfReader(pdf);pages=len(reader.pages)
subprocess.run([shutil.which('pdftoppm'),'-scale-to','1600','-png',str(pdf),str(out/'page')],check=True)
images=[out/f'page-{i:0{len(str(pages))}d}.png' for i in range(1,pages+1)]
font=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',18)
for batch in range(0,pages,6):
    sheet=Image.new('RGB',(1260,1230),'#e8ebee');draw=ImageDraw.Draw(sheet)
    for j,path in enumerate(images[batch:batch+6]):
        im=Image.open(path).convert('RGB');im.thumbnail((400,565))
        x=15+(j%3)*420;y=35+(j//3)*610
        sheet.paste(im,(x,y));draw.text((x,y-25),f'Pagina {batch+j+1}',font=font,fill='#163d42')
    sheet.save(out/f'contact-{batch//6+1}.png')
texts=[p.extract_text() or '' for p in reader.pages]
summary={'pages':pages,'characters_per_page':[len(t) for t in texts],
 'short_pages':[i+1 for i,t in enumerate(texts) if len(t)<150],
 'replacement_characters':sum(t.count('\ufffd') for t in texts),
 'pdf_sha256':hashlib.sha256(pdf.read_bytes()).hexdigest()}
(out/'qa-summary.json').write_text(json.dumps(summary,indent=2),encoding='utf-8')
(out/'extracted.txt').write_text('\n\n'.join(f'PAGE {i+1}\n{t}' for i,t in enumerate(texts)),encoding='utf-8')
print(json.dumps(summary))
