"""Render the final PDF and build contact sheets for mandatory visual review."""
from pathlib import Path
import json,shutil,subprocess
from pypdf import PdfReader
from PIL import Image,ImageDraw,ImageFont
ROOT=Path(__file__).resolve().parents[2]
pdf=ROOT/'output/pdf/multiscape-conectividad-callbacks-informe.pdf'
out=ROOT/'tmp/pdfs';out.mkdir(parents=True,exist_ok=True)
reader=PdfReader(pdf);pages=len(reader.pages)
poppler=shutil.which('pdftoppm')
if poppler:
    subprocess.run([poppler,'-scale-to','1400','-png',str(pdf),str(out/'report')],check=True)
    images=[out/f'report-{i:0{len(str(pages))}d}.png' for i in range(1,pages+1)]
else:
    import pypdfium2 as pdfium
    doc=pdfium.PdfDocument(str(pdf));images=[]
    for i in range(pages):
        path=out/f'report-{i+1:02d}.png'
        doc[i].render(scale=1.65).to_pil().save(path);images.append(path)
font=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',18)
for batch in range(0,pages,9):
    sheet=Image.new('RGB',(1260,1850),'#e8ebee');draw=ImageDraw.Draw(sheet)
    for index,path in enumerate(images[batch:batch+9]):
        image=Image.open(path).convert('RGB');image.thumbnail((400,565))
        x=15+(index%3)*420;y=35+(index//3)*615
        sheet.paste(image,(x,y));draw.text((x,y-25),f'Página {batch+index+1}',font=font,fill='#163d42')
    sheet.save(out/f'contact-{batch//9+1}.png')
texts=[p.extract_text() or '' for p in reader.pages]
summary={'pages':pages,'characters_per_page':[len(t) for t in texts],
 'short_pages':[i+1 for i,t in enumerate(texts) if len(t)<150],
 'replacement_characters':sum(t.count('\ufffd') for t in texts),
 'rendered_pages':[str(p.relative_to(ROOT)) for p in images]}
(out/'qa-summary.json').write_text(json.dumps(summary,indent=2,ensure_ascii=False),encoding='utf-8')
(out/'extracted.txt').write_text('\n\n'.join(f'PAGE {i+1}\n{t}' for i,t in enumerate(texts)),encoding='utf-8')
print(json.dumps(summary,ensure_ascii=False))
