import math,random
from collections import Counter,defaultdict,deque,namedtuple
from dataclasses import dataclass,field
from itertools import permutations,combinations,product,groupby,accumulate,islice,count,chain
from functools import reduce,lru_cache
import statistics
print(math.pi,math.sqrt(2),math.floor(-2.5),math.ceil(2.1),math.factorial(20),math.gcd(12,18),math.log(100,10),math.log10(1000),math.log2(8),math.hypot(3,4),math.comb(5,2),math.isqrt(99),math.sin(1),math.degrees(math.pi),math.inf)
c=Counter('mississippi');print(c,c.most_common(2),c['z'])
d=defaultdict(list);d['a'].append(1);print(dict(d),d['a'])
q=deque([1,2,3],maxlen=3);q.append(4);q.appendleft(0);print(list(q),q.popleft())
P=namedtuple('P','x y');p=P(1,y=2);print(p,p.x,p[1],p==P(1,2));x,y=p;print(x,y)
@dataclass
class T:
    name:str
    n:int=0
    l:list=field(default_factory=list)
    def up(self):self.n+=1;return self
t=T('a');t.up();t.l.append(3);print(t,T('b').l,t==T('a',1,[3]))
@dataclass(order=True,frozen=True)
class F:
    a:int
    b:int=2
print(F(1)<F(2),{F(1):3}[F(1)],sorted([F(3),F(1)]))
try:F(1).a=3
except Exception as e:print(type(e).__name__ in('FrozenInstanceError','AttributeError'))
print(list(permutations([1,2,3],2)),list(combinations('abc',2)),list(product([0,1],repeat=2)))
print([(k,list(g)) for k,g in groupby('aabbb')],list(accumulate([1,2,3])),list(islice(count(5),3)),list(chain([1],[2])))
print(reduce(lambda a,b:a*b,[1,2,3,4]))
@lru_cache(maxsize=None)
def fib(n):return n if n<2 else fib(n-1)+fib(n-2)
print(fib(100))
print(statistics.mean([1,2,3,4]),statistics.median([3,1,2]),statistics.stdev([1,2,3,4]))
def deco(f):
    def w(*a,**k):
        print('vor',f.__name__);r=f(*a,**k);print('nach');return r
    return w
@deco
def hi(n='x'):print('hi',n);return n
hi();hi('y')
class Stack:
    def __init__(self):self.i=[]
    def __len__(self):return len(self.i)
    def __iter__(self):return iter(self.i)
    def __contains__(self,x):return x in self.i
    def __getitem__(self,k):return self.i[k]
    def __call__(self,z):return z
    def __enter__(self):print('in');return self
    def __exit__(self,*a):print('out',a[0] is None);return True
s=Stack();s.i+= [1,2];print(len(s),[*s],2 in s,s[0],s(5),bool(Stack()))
with Stack() as z:
    print('w');raise ValueError('q')
class E(Exception):
    def __init__(self,m,c):super().__init__(m);self.c=c
try:raise E('mm',5)
except E as e:print(e,e.c,type(e).__name__)
def outer():
    n=0
    def inc():
        nonlocal n
        n+=1
        return n
    inc();return inc()
print(outer())
g=5
def setg():
    global g
    g=6
setg();print(g)
m=[[0]*3 for _ in range(2)];m[0][1]=5;print(m,[list(r) for r in zip(*m)])
print("""mehr
zeilig""",r'\n','a' 'b',b if (b:=3) else 0)
print(10**20//3,-10**20%7,(1<<70)>>3,~5,5^3,5|8,0x1f,0b11,1_000,divmod(-7,2),pow(3,100,7),abs(-3),2**0.5)
class Tree:
    def __init__(self,v):self.v,self.l,self.r=v,None,None
    def add(self,v):
        if v<self.v:
            if self.l:self.l.add(v)
            else:self.l=Tree(v)
        elif self.r:self.r.add(v)
        else:self.r=Tree(v)
    def walk(self):
        if self.l:yield from self.l.walk()
        yield self.v
        if self.r:yield from self.r.walk()
t=Tree(5)
for v in [3,8,1,4,9]:t.add(v)
print(list(t.walk()))
assert True
try:assert 1==2,'nein'
except AssertionError as e:print('A',e)
try:
    try:raise ValueError('a')
    except ValueError:raise
except ValueError as e:print('re',e)
print([x for x in [[1,2],[3]] for x in x],{x%3 for x in range(9)},sorted({'b':1,'a':2}),list(reversed([1,2])))
print(type(1),type('a'),type([]),type(t).__name__,type(None))
print('ä'.upper(),'ß',len('äö'),ord('A'),chr(97))
print(f"{'x':-^9}{1.0}{1.5e-7}{123456789.123:,.2f}{-5:+}{5:+}{3:>4}{True}{None}{[1.0,'a']}{3.0:.0f}{12.5:.0f}{1e6:e}{0.00001234:.3g}{1234.5:g}")
