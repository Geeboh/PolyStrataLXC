"""Regenerate the status sheet from PLAN.md using ReportLab."""
from pathlib import Path
from reportlab.pdfgen.canvas import Canvas
from reportlab.lib.colors import HexColor
from reportlab.lib.pagesizes import A4
base=Path(__file__).resolve().parent
rows=[x.strip('|').split('|') for x in (base/'PLAN.md').read_text().splitlines() if x.startswith('| M') and x[3].isdigit()]
pdf=Canvas(str(base.parent/'PolyStrataLXC_Overview.pdf'),pagesize=A4)
pdf.setTitle('PolyStrataLXC | Pilot overview')
ink='#142E40'
teal='#006C62'
def box(x,y,w,h,c):
    pdf.setFillColor(HexColor(c))
    pdf.rect(x,y,w,h,stroke=0,fill=1)
def line(x,y,s,size=11,c=ink,b=False):
    pdf.setFillColor(HexColor(c))
    pdf.setFont('Helvetica-Bold' if b else 'Helvetica',size)
    pdf.drawString(x,y,s)
box(0,640,596,203,ink)
line(40,792,'GEEBOH    /    LOCAL INFERENCE                                     PILOT    0.1',10,'#73E4C8',True)
line(40,730,'PolyStrataLXC',38,'#FFFFFF',True)
line(41,697,'Qwen4-35B-A3B on a Radeon RX 5700 XT and EPYC 7302',14,'#FFFFFF')
line(41,669,'Proxmox   /   Ubuntu 24.04   /   Australia/Hobart',11,'#BEE8EF')
line(40,603,'Deployment sequence',18,ink,True)
marked=False
for i,(m,desc,status) in enumerate(rows):
    y=551-51*i
    here=not marked and status.strip()!='Complete'
    if here:
        marked=True
    box(38,y-12,519,42,'#D7F6EB' if here else '#F0F5F6')
    line(49,y+4,m.strip(),11,teal,True)
    line(87,y+4,desc.strip(),10)
    line(467,y+4,'WE ARE HERE' if here else status.strip().upper(),9,teal,True)
line(40,240,'Operating envelope',17,ink,True)
for i,(k,v) in enumerate([('Guest','16 logical CPUs, 96 GiB RAM, 320 GiB NVMe disk and DHCP.'),('Access','The SSH key stays on agentic. The guest runs inference as a separate user.'),('Model','UD-IQ4_XS baseline, Cloudroom and optional Turbo Brilliance Q6_K.'),('Delivery','Use a private HTTPS endpoint and a selectable OMP provider.')]):
    line(40,210-25*i,k,10,teal,True)
    line(109,210-25*i,v,10)
box(40,103,514,1,'#B2CDD1')
line(40,81,'Post-M5 optimisation    /    Separate from pilot delivery',11,ink,True)
line(40,64,'GPU and RAM caching, agent turns, 64K to 256K trials, then profile selection.',10,ink)
line(40,41,'docs/OPTIMISATION.md    |    prompts/04-OPTIMISE.md    |    github.com/Geeboh/PolyStrataLXC',9,teal)
pdf.save()
