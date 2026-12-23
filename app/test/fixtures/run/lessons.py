# typische Unterrichtsprogramme
def bubble(l):
    l=l[:]
    for i in range(len(l)):
        for j in range(len(l)-1-i):
            if l[j]>l[j+1]: l[j],l[j+1]=l[j+1],l[j]
    return l
print(bubble([5,2,9,1]))
def hanoi(n,a='A',b='B',c='C'):
    if n: 
        hanoi(n-1,a,c,b); print(a,'->',c); hanoi(n-1,b,a,c)
hanoi(2)
text="""Der Hund und die Katze und der Vogel"""
z={}
for w in text.lower().split():
    z[w]=z.get(w,0)+1
for w,n in sorted(z.items(),key=lambda p:(-p[1],p[0])): print(f"{w:<8}{n:>3}")
class Konto:
    """Ein Konto."""
    zins:float=0.02
    def __init__(self,inhaber:str,stand:float=0.0)->None:
        self.inhaber=inhaber
        self.__stand=stand
    def ein(self,b:float)->None:
        if b<=0: raise ValueError("Betrag muss positiv sein")
        self.__stand+=b
    @property
    def stand(self): return self.__stand
    @stand.setter
    def stand(self,w): self.__stand=w
k=Konto("A",10); k.ein(5); print(k.stand); k.stand=3; print(k.stand)
try: k.ein(-1)
except ValueError as f: print("Fehler:",f)
else: print("nie")
from abc import ABC, abstractmethod
class Form(ABC):
    @abstractmethod
    def flaeche(self): ...
class Kreis(Form):
    def __init__(self,r): self.r=r
    def flaeche(self): return 3.14*self.r**2
class Q(Form):
    def __init__(self,a): self.a=a
    def flaeche(self): return self.a**2
for f in (Kreis(1),Q(2)): print(type(f).__name__,f.flaeche())
