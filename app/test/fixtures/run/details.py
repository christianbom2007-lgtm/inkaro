x=5
x+=1;x*=2;x//=5;x**=3;x-=1;x%=4;print(x)
print("a" "b", 'it\'s', "\u00e4 \x41 \N{BULLET}" if False else '')
l=[3,1,2];l.sort();l.append(4);l.extend([5]);l.insert(0,0);l.remove(3);print(l,l.pop(),l.pop(0),l.index(2),l.count(2),l)
a=b=[];a.append(1);print(b,a is b)
def h(*,k): return k
try: h(1)
except TypeError as e: print('T')
try: h()
except TypeError as e: print('T')
def m(l=[]): l.append(1); return l
m();print(m())
i=10
while i>0:
    i-=3
    if i==4: continue
    print(i,end=' ')
print()
print([ (i,j) for i in range(3) for j in range(i) ],[[j for j in range(i)] for i in range(3)])
print(sum([0.1]*10),0.1*3,1e-7,1.0e21,123456789012345678.0,2/3,100.0,1e22)
print(''.join(sorted("hello")),"-"*10,[0]*3,(1,2)+(3,))
print(not True or False and True, 5 if [] else 6)
print("%s hat %d" % ("Ada",3), "%.1f%%" % 45.678)
def gen():
    try:
        yield 1
        yield 2
    finally: print('zu')
for q in gen(): print(q)
it=iter([1,2]);print(next(it),next(it),next(it,'Ende'))
try: next(it)
except StopIteration: print('stop')
print(isinstance(True,int),isinstance(1,(int,str)),isinstance('a',str),type(3)==int,type('a') is str)
print("Zeile1\nZeile2".splitlines(),"a-b-c".rsplit('-',1),"abc"[::-1],"abc"[-1],"x=1".partition('='))
print(bin(10),hex(255),oct(8),int('101',2),chr(8364),ord('€'),ascii('a'))
import math
print(math.trunc(-3.7),math.pow(2,3),math.exp(0),round(math.e,3),math.fsum([.1]*10),math.prod([1,2,3]),math.dist((0,0),(3,4)))
class V:
    def __init__(s,x,y): s.x,s.y=x,y
    def __mul__(s,k): return V(s.x*k,s.y*k)
    __rmul__=__mul__
    def __neg__(s): return s*-1
    def __abs__(s): return (s.x**2+s.y**2)**.5
    def __str__(s): return f"({s.x}, {s.y})"
    def __bool__(s): return bool(s.x or s.y)
    def __hash__(s): return hash((s.x,s.y))
    def __eq__(s,o): return (s.x,s.y)==(o.x,o.y)
print(V(1,2)*2,3*V(1,2),-V(1,2),abs(V(3,4)),bool(V(0,0)),len({V(1,1),V(1,1)}))
class Z:
    def __init__(s): s.i=0
    def __iter__(s): return s
    def __next__(s):
        s.i+=1
        if s.i>3: raise StopIteration
        return s.i
print(list(Z()),[*Z()])
def tief(d,e=0):
    for k,v in d.items():
        print(' '*e+k)
        if isinstance(v,dict): tief(v,e+2)
tief({'a':{'b':{'c':1}},'d':2})
def r():
    try: return 'a'
    finally: print('f')
print(r())
for a,(b,c) in [(1,(2,3))]: print(a,b,c)
print({**{'a':1},'b':2},[*range(3),*'ab'])
global_=1
del global_
try: global_
except NameError as e: print(e)
try: [].foo
except AttributeError as e: print(e)
try: None+1
except TypeError as e: print(e)
try: len(5)
except TypeError as e: print(e)
try: 'abc'[10]
except IndexError as e: print(e)
try: raise RuntimeError
except RuntimeError as e: print(repr(e),str(e)=='')
try: a,b=1,2,3
except ValueError as e: print(e)
try: a,b=[1]
except ValueError as e: print(e)
def u():
    print(uu); uu=1
try: u()
except UnboundLocalError as e: print('U')
