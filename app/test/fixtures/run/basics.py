print(1,2.5,"x",None,True,[1,'a',(1,),{2:3},{1}],sep='-',end='!\n')
print(7//2,-7//2,7%3,-7%3,7%-3,-7.5%2,-7.5//2,2**10,2**-1,2**100,10/4,1e16,1e15,1e-5,0.0001,1/3,-0.0)
print(0.1+0.2,round(2.5),round(3.5),round(2.675,2),round(1234,-2),round(1.5),round(-2.5),1e300*1e10)
print(int('42'),int(3.9),int(-3.9),float('1e3'),str(12)+'a',int('ff',16),bool([]),bool('a'))
a,*b,c=[1,2,3,4,5];print(a,b,c)
x=[i*i for i in range(10) if i%2];print(x,x[::-1],x[1:3],x[-2:],x[::2])
x[1:3]=[9,9,9];print(x);del x[0];print(x)
d={'a':1,'b':2};d['c']=3
for k,v in d.items():print(k,v)
print(d.keys(),d.values(),d.items(),'a' in d,d.get('z',0),{k:v*2 for k,v in d.items()})
def f(a,b=2,*args,c=3,**kw):return a,b,args,c,kw
print(f(1),f(1,3,4,5,c=6,d=7),f(*[1,2],**{'c':9}))
class A:
    n=0
    def __init__(self,x):self.x=x;A.n+=1
    def __repr__(self):return f'A({self.x})'
    def __add__(self,o):return A(self.x+o.x)
    def __eq__(self,o):return self.x==o.x
    def __lt__(self,o):return self.x<o.x
    @property
    def dbl(self):return self.x*2
    @staticmethod
    def s():return 's'
    @classmethod
    def c(cls):return cls.__name__
class B(A):
    def __init__(self,x):super().__init__(x);self.y=1
    def __str__(self):return 'B!'
print(A(1)+A(2),B(3),repr(B(3)),A.n,A(2)==A(2),A(3).dbl,A.s(),B.c(),sorted([A(3),A(1)]),max(A(3),A(5)),isinstance(B(1),A))
try:
    1/0
except ZeroDivisionError as e:print('err',e)
finally:print('fin')
try:{}['k']
except KeyError as e:print(e,repr(e))
try:[1][5]
except (IndexError,KeyError) as e:print(e)
try:int('x')
except ValueError as e:print(e)
try:'a'+1
except TypeError as e:print(e)
def g():
    yield 1
    x=yield 2
    yield from [3,4]
print(list(g()),sum(i for i in g()))
def fib(n):
    a,b=0,1
    while a<n:
        yield a
        a,b=b,a+b
print(*fib(50))
print(f'{3.14159:.2f} {42:05d} {"a":>5}|{"b":<5}|{"c":^5}| {1234567:,} {0.256:.1%} {255:x} {255:#b} {x!r} {1e10:g} {d["a"]}')
print('%5.2f %d %s %-5s|%05d'%(3.14159,7,'x','ab',42),'{1} {0}'.format(1,2),'{:>8.3f}|{n}'.format(2.5,n=1))
s='Hello World'
print(s.upper(),s.lower(),s.swapcase(),s.split(),s.replace('l','L'),s.find('o'),s.rfind('o'),s.count('l'),s[::-1],s.center(21,'*'),s.title(),s.startswith('He'),'a,b,,c'.split(','),','.join('abc'),' x '.strip()+'|','42'.zfill(5),'abc'.isalpha(),'a b c'.split(' ',1))
n=0
while True:
    n+=1
    if n==3:continue
    if n>5:break
else:print('no')
for i in range(3):pass
else:print('else',i)
print((lambda x,y=1:x+y)(3))
print(sorted(['b','A','c'],key=str.lower,reverse=True),list(zip('ab',[1,2])),list(enumerate('ab',1)),list(map(int,'123')),any([0,1]),all([]),min(3,1),max([1,5],key=lambda v:-v))
print({1,2}|{3},{1,2}&{2},{1,2}-{2},{1}<={1,2},set())
print(1<2<3,1<3<2,not 1,1 and 0,None or 'x',1 if 0 else 2,None is None)
print(input) if False else print('ok')
