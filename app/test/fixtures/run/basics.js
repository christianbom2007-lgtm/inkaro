console.log(1,2.5,"x",null,undefined,true,[1,'a',[2]],{a:1,'b-c':2,c:{d:{e:{f:1}}}},-0,1e21,1e-7,0.1+0.2,5/2,7%3,-7%3,2**10,1/0,NaN);
let a=5; const b=[1,2,3,4,5]; var c='hi';
a+=2;a*=3;a--;console.log(a,a++,++a,b.length,`${c} ${a+1}`);
console.log(b.map(x=>x*2),b.filter(x=>x%2),b.reduce((s,x)=>s+x,0),b.slice(1,3),b.indexOf(3),b.includes(9),b.find(x=>x>3),b.some(x=>x>4),b.every(x=>x>0),[...b].reverse(),b.join('-'));
const [x,,y=9,...z]=b;const {p,q:{r=7}={},...o}={p:1,s:2,t:3};console.log(x,y,z,p,r,o);
function f(a,b=2,...c){return [a,b,c,arguments.length]}
console.log(f(1),f(1,2,3,4),f.length,f.name,(()=>1).name,f);
class A{ static n=0; #g=1; x=2; constructor(v){this.v=v;A.n++} get g(){return this.#g} set g(z){this.#g=z} m(){return 'A.m'} static s(){return 's'} toString(){return `A(${this.v})`} }
class B extends A{ constructor(v){super(v);this.w=1} m(){return super.m()+'B'} }
const e=new B(3);e.g=5;console.log(e,e.g,e.m(),A.n,B.s(),`${e}`,e instanceof A,A,B,typeof A,String(e));
try{null.x}catch(err){console.log(err.message,err.name,err instanceof TypeError)}
try{undefined.foo.bar}catch(err){console.log(err.message)}
try{let u={};u.foo()}catch(err){console.log(err.message)}
try{const k=1;k=2}catch(err){console.log(err.message)}
try{zz}catch(err){console.log(err.message)}
try{throw new RangeError('hm')}catch({name,message}){console.log(name,message)}finally{console.log('fin')}
class E2 extends Error{constructor(m){super(m);this.name='E2'}}
try{throw new E2('eigen')}catch(z){console.log(z.name,z.message,z instanceof E2,z instanceof Error,String(z))}
for(let i=0;i<3;i++){if(i==1)continue;console.log(i)}
for(const k in {a:1,b:2})console.log(k); for(const v of 'ab')console.log(v);
let w=0;while(true){if(++w>3)break}console.log(w);do{w--}while(w>0);console.log(w);
outer:for(let i=0;i<3;i++)for(let j=0;j<3;j++){if(j==1)continue outer;if(i==2)break outer;console.log(i,j)}
switch(3){case 1:console.log('no');case 3:console.log('drei');case 4:console.log('vier');break;default:console.log('d')}
const fs=[];for(let i=0;i<3;i++)fs.push(()=>i);console.log(fs.map(f=>f()));
var gs=[];for(var i=0;i<3;i++)gs.push(()=>i);console.log(gs.map(f=>f()));
const m=new Map([['a',1],['b',2]]);m.set('c',{x:1});console.log(m,m.get('a'),m.size,[...m.keys()],m.has('z'));
const s=new Set([1,2,2,3]);console.log(s,s.size,[...s]);
console.log("Hello".toUpperCase(),'a,b'.split(','),'abc'.at(-1),'abc'.slice(-2),' x '.trim(),'ab'.repeat(2),'5'.padStart(3,'0'),'aXbX'.replace('X','_'),'aXbX'.replaceAll('X','_'),'abc'.charCodeAt(0),'a-b'.replace(/-(.)/g,(_,c)=>c.toUpperCase()));
console.log((3.14159).toFixed(2),(1.005).toFixed(2),(255).toString(16),(255).toString(2),parseInt('42px'),parseFloat('3.5a'),Number('12'),Number('x'),+'3',(1234.5).toLocaleString(),(1234567.891).toLocaleString('de-DE'),(0.000001234).toString(),(123.456).toPrecision(4));
console.log(1+'2','3'*'4','5'-2,[]+[],[]+{},1<2<3,null==undefined,null===undefined,'1'==1,!!'',null??5,0||3,0??3,typeof null,typeof undefined,typeof (()=>1));
console.log([3,1,10,2].sort(),[3,1,10,2].sort((a,b)=>a-b),['b','a'].sort(),[1,[2,[3,[4]]]].flat(),[1,[2,[3]]].flat(Infinity),Array.from({length:3},(_,i)=>i*i),Array(3).fill(0),new Array(5),[1,,3]);
console.log(Object.keys({b:1,a:2,1:3}),Object.values({a:1}),Object.entries({a:1,b:2}),{...{a:1},b:2},Object.assign({},{z:1}));
console.log(JSON.stringify({a:[1,2,{b:null}],c:'x"y',d:undefined,e:()=>1}),JSON.stringify([1,{a:2}],null,2),JSON.parse('{"a":[1,2,{"b":null}]}'));
const cnt=(()=>{let n=0;return{inc:()=>++n,get n(){return n}}})();cnt.inc();cnt.inc();console.log(cnt.n,cnt);
console.log(Math.max(1,5,3),Math.min(),Math.round(2.5),Math.round(-2.5),Math.floor(-1.5),Math.sqrt(16),Math.PI,Math.hypot(3,4),Math.sign(-3),Math.trunc(-4.7),Math.cbrt(27),Math.log10(1000));
console.log([1.5,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30]);
console.log(['apple','banana','cherry','date','elderberry','fig','grape','honeydew']);
console.log({name:'Ada Lovelace',beruf:'Mathematikerin',geboren:1815,werke:['Notizen','Briefe','Tagebuch'],adresse:{ort:'London',land:'England'}});
console.log([{id:1,name:'Anna',alter:20},{id:2,name:'Bernd',alter:30},{id:3,name:'Clara',alter:25}]);
console.log(10n**20n,5n+3n,7&3,5|2,6^3,~5,1<<4,-16>>2,-1>>>28,0xff,0b101,1_000);
