from reportlab.pdfgen.canvas import Canvas
from reportlab.lib.pagesizes import A4
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
for f,n in [('Arial','R'),('Arial Bold','B')]:
    pdfmetrics.registerFont(TTFont(n,'/System/Library/Fonts/Supplemental/'+f+'.ttf'))
w,h=A4
c=Canvas('A4-test.pdf', pagesize=A4)
c.setTitle('Проверка печати Canon LBP2900B')
c.setAuthor('LBP2900B USB')
def text(x,y,s,size=11,font='R',k=0):
    c.setFont(font,size);c.setFillGray(k);c.drawString(x,h-y,s)
def line(x,y,x1,y1,t=.6):
    c.setLineWidth(t);c.line(x,h-y,x1,h-y1)
for x,dx in [(26,12),(w-26,-12)]:
    for y,dy in [(26,12),(h-26,-12)]:
        line(x,y,x+dx,y);line(x,y,x,y+dy)
text(48,65,'ПРОВЕРКА ПЕЧАТИ',10,'B')
text(w-141,65,'A4   /   600 dpi   /   USB',9)
line(48,81,w-48,81,1)
text(47,126,'Canon LBP2900B',32,'B')
text(48,152,'Apple Silicon     /     CAPT     /     Монохромная печать',12)
text(48,211,'01     Чёткость текста',15,'B')
for i,size in enumerate([8,10,12,16]):
    text(48,245+i*30,str(size)+' пт',10,'R',.3)
    text(112,245+i*30,'Съешь ещё этих мягких французских булок. 0123456789',size)
line(48,360,w-48,360)
text(48,397,'02     Оттенки серого',15,'B')
for i,q in enumerate([5,10,20,30,40,50,60,70,80,90,100]):
    x=48+i*46
    c.setFillGray(1-q/100)
    c.rect(x,h-466,39,37,stroke=0,fill=1)
    text(x,485,str(q)+'%',9)
line(48,518,w-48,518)
text(48,557,'03     Линии и масштаб',15,'B')
for i,t in enumerate([.25,.5,1,1.5]):
    y=591+i*19
    text(48,y+3,str(t).replace('.',',')+' пт',9)
    line(112,y,w-48,y,t)
unit=72/25.4
line(112,705,112+unit*100,705)
for i in range(101):
    x=112+unit*i
    line(x,705,x,705-(12 if not i%10 else 7 if not i%5 else 3),.45)
    if not i%10: text(x-3,720,str(i),8)
text(414,705,'Длина шкалы 100 мм',11,'B')
line(48,752,w-48,752)
text(48,779,'Проверьте, что видны четыре угловые метки, текст читается, а линии непрерывны.',11)
c.showPage();c.save()
